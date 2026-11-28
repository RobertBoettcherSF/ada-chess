with Chess.Rules;
with Chess.Zobrist;
package body Chess.Search is

   No_Move : constant Move := (From => 0, To => 0, Kind => Quiet, Promo => Empty);

   function Slot (K : Unsigned_64) return Natural is
     (Natural (K and Unsigned_64 (TT_Size - 1)));

   --  Mate scores are stored relative to the node, not the root.
   function To_TT (V : Integer; Ply : Natural) return Integer is
     (if V >= Mate_Value - 1_000 then V + Ply
      elsif V <= -(Mate_Value - 1_000) then V - Ply else V);

   function From_TT (V : Integer; Ply : Natural) return Integer is
     (if V >= Mate_Value - 1_000 then V - Ply
      elsif V <= -(Mate_Value - 1_000) then V + Ply else V);

   procedure Set_Limits
     (S : in out Search_State; Budget, Node_Limit, Root_Limit : Natural) is
   begin
      S.Budget := Budget;
      S.Node_Limit := Node_Limit;
      S.Root_Limit := Root_Limit;
   end Set_Limits;

   type Last_Move is record
      Kind      : Piece_Kind;
      Capture   : Boolean;
      Promotion : Boolean;
   end record;

   function Is_Noisy (M : Move) return Boolean is
     (M.Kind in Capture | En_Passant or else M.Promo /= Empty);

   function Order_Key (P : Position; M : Move) return Integer is
      Victim : constant Integer :=
        (if M.Kind = En_Passant then 100
         elsif M.Kind = Capture then Piece_Value (Kind_Of (P.Cells (M.To))) else 0);
      Key : Integer := 0;
   begin
      if M.Kind in Capture | En_Passant then
         Key := 10_000 + 10 * Victim - Piece_Value (Kind_Of (P.Cells (M.From))) / 10;
      end if;
      if M.Promo /= Empty then
         Key := Key + 9_000 + Piece_Value (Kind_Of (M.Promo));
      end if;
      return Key;
   end Order_Key;

   --  Endgame pawn push of the side to move worth searching deeper: to its
   --  6th or 7th rank (v0.8), or a passed pawn to its 5th rank or beyond
   --  (v0.9: passed pawns and pawn races). Seventh_Only (quiescence): to
   --  the 7th, or a passed pawn to the 6th or 7th.
   function Pawn_To_Rank (P : Position; M : Move; Seventh_Only : Boolean) return Boolean is
      R   : constant Rank_Index := Rank_Of (M.To);
      Own : Rank_Index;                    --  rank from the mover's side, 0 .. 7
   begin
      if P.Cells (M.From) = Empty or else Kind_Of (P.Cells (M.From)) /= Pawn then
         return False;
      end if;
      Own := (if P.Side = White then R else 7 - R);
      if Own = 6 or else (not Seventh_Only and then Own = 5) then
         return True;
      end if;
      return Own >= (if Seventh_Only then 5 else 4) and then Chess.Material.Is_Passed (P, M.To, P.Side);
   end Pawn_To_Rank;

   --  Context passed below a null move (no piece moved, nothing taken).
   Null_Info : constant Last_Move := (Kind => Pawn, Capture => False, Promotion => False);

   --  Side C has a piece other than king and pawns (null-move guard).
   function Has_Pieces (P : Position; C : Color) return Boolean is
   begin
      for Sq in Square loop
         if Is_On_Board (Sq) and then P.Cells (Sq) /= Empty
           and then Color_Of (P.Cells (Sq)) = C
           and then Kind_Of (P.Cells (Sq)) not in Pawn | King
         then
            return True;
         end if;
      end loop;
      return False;
   end Has_Pieces;

   function Info_Of (P : Position; M : Move) return Last_Move is
     ((Kind      => Kind_Of (P.Cells (M.From)),
       Capture   => M.Kind in Capture | En_Passant,
       Promotion => M.Promo /= Empty));

   --  Stable insertion sort of Order (1 .. Count), highest Key first
   --  (Key is indexed by move number). Root order and iteration re-order.
   procedure Sort_Order (Order : in out Order_Array; Count : Move_Count; Key : Key_Array) is
   begin
      for I in 2 .. Count loop
         declare
            J : Natural := I;
            X : constant Move_Count := Order (I);
         begin
            while J > 1 and then Key (Order (J - 1)) < Key (X) loop
               Order (J) := Order (J - 1);
               J := J - 1;
            end loop;
            Order (J) := X;
         end;
      end loop;
   end Sort_Order;

   --  Divides every history entry by Div (0 clears the table).
   procedure Scale_History (H : in out History_Table; Div : Natural) is
   begin
      for C in Color loop
         for F in Square loop
            for T in Square loop
               H (C, F, T) := (if Div = 0 then 0 else H (C, F, T) / Div);
            end loop;
         end loop;
      end loop;
   end Scale_History;

   ------------------------------------------------------------------
   --  Pruning, reduction and extension rules (v0.11: named predicates
   --  with their bounds; behaviour as in v0.6 / v0.8 / v0.9).
   ------------------------------------------------------------------

   --  Null-move pruning may be tried (the caller then also needs the
   --  static leaf value >= Beta): pruning on, main search, not right
   --  after a null move, not in check, Depth >= Null_Min_Depth, Beta not a
   --  mate score, and the side to move has a piece besides king and pawns
   --  (zugzwang guard).
   function Null_Move_Allowed
     (S : Search_State; P : Position; Depth : Integer; Beta : Integer;
      Can_Null, In_Chk : Boolean) return Boolean is
     (S.Pruning and then Depth > 0 and then Can_Null and then not In_Chk
      and then Depth >= Null_Min_Depth and then not Is_Mate_Score (Beta)
      and then Has_Pieces (P, P.Side));

   --  Null-move reduction: R = 2, 3 from Null_Deep_Depth.
   function Null_Reduction (Depth : Integer) return Natural is
     (if Depth >= Null_Deep_Depth then 3 else 2);

   --  Late-move reduction (one ply) for the Searched-th move M (already
   --  made in P_After): main search with pruning, Depth >= LMR_Min_Depth,
   --  from move LMR_First_Move on, mover not in check, no endgame at the
   --  root, not extended, ordered below the killers (so quiet, not the TT
   --  move or a killer), not a capture or promotion, and not giving check.
   function Late_Move_Reduction
     (S : Search_State; Depth : Integer; Searched : Natural; In_Chk : Boolean;
      Ext : Natural; Key : Integer; M : Move; P_After : Position) return Natural is
     (if Depth >= LMR_Min_Depth and then Searched >= LMR_First_Move and then not In_Chk
        and then not S.Endgame and then Ext = 0
        and then Key < Killer_2_Key and then not Is_Noisy (M)
        and then not In_Check (P_After, P_After.Side)
      then 1 else 0);

   --  Moves searched in quiescence (Depth <= 0, not in check): captures,
   --  promotions, and in an endgame pushes to the 7th or passed pawns to
   --  the 6th/7th. Everything is searched in the main search or in check.
   function Searched_Here
     (S : Search_State; P : Position; M : Move; Q_Search, In_Chk : Boolean) return Boolean is
     (not Q_Search or else In_Chk or else Is_Noisy (M)
      or else (S.Endgame and then Pawn_To_Rank (P, M, True)));

   --  Endgame extension: one ply for a pawn push to the 6th/7th or a
   --  passed pawn to the 5th or beyond, in the main search and below
   --  Max_Ply - Extension_Ply_Margin.
   function Extension
     (S : Search_State; P : Position; M : Move; Q_Search : Boolean; Ply : Natural) return Natural is
     (if S.Endgame and then not Q_Search and then Ply < Max_Ply - Extension_Ply_Margin
        and then Pawn_To_Rank (P, M, False) then 1 else 0);

   -----------
   -- Start --
   -----------

   procedure Start
     (S : in out Search_State; P : Position; Legal : Move_List;
      W : Weight_Array; Plies : Natural; Budget : Natural;
      Use_TT : Boolean := True; Depth_Limit : Positive := Max_Depth;
      Pruning : Boolean := True)
   is
      Keys : Key_Array := [others => 0];
      U    : Undo_Info;
      L    : Move_List;
   begin
      S.Active := True;
      S.Done := False;
      S.Root := P;
      S.Legal := Legal;
      S.W := W;
      S.Hist_Plies := Plies;
      S.Depth := 2;
      S.Next := 1;
      S.Best_Depth := 0;
      S.Mate_In_One := 0;
      S.Nodes := 0;
      S.Budget := Budget;
      S.Node_Limit := (if Budget > Natural'Last / 2 then Natural'Last else 2 * Budget);
      S.Root_Limit := Default_Root_Limit;
      S.Use_TT := Use_TT;
      S.Depth_Limit := Depth_Limit;
      S.TT_Hits := 0;
      S.Pruning := Pruning;
      S.Draw_Hits := 0;
      declare
         Root_Sum : constant Chess.Material.Summary := Chess.Material.Summarise (P);
      begin
         S.Endgame := Chess.Material.Is_Endgame (Root_Sum);
         S.Has_Ahead := Chess.Material.Has_Ahead (Root_Sum);
         S.Ahead := Chess.Material.Ahead_Side (Root_Sum);
      end;
      S.Null_Cuts := 0;
      Scale_History (S.History, 0);
      if Use_TT then
         for I in S.TT'Range loop     --  a loop: no 1.5 MB temporary on the stack
            S.TT (I).Bound := Empty_Slot;
         end loop;
      end if;
      S.Iter_Start := 0;
      S.Exact := [others => False];
      S.Has_Reply := [others => False];
      S.Best_Exact := [others => False];
      S.Best_Has_Reply := [others => False];
      S.Scores := [others => 0];
      S.Best_Scores := [others => 0];
      for K in S.Killers'Range loop
         S.Killers (K) := [others => No_Move];
      end loop;
      --  Root order: captures and promotions first (MVV-LVA).
      for I in 1 .. Legal.Count loop
         Keys (I) := Order_Key (P, Legal.Items (I));
         S.Order (I) := I;
      end loop;
      Sort_Order (S.Order, Legal.Count, Keys);
      --  Mate in one is always played.
      for I in 1 .. Legal.Count loop
         Make_Move (S.Root, Legal.Items (I), U);
         Generate_Legal (S.Root, L);
         if L.Count = 0 and then In_Check (S.Root, S.Root.Side) then
            S.Mate_In_One := I;
         end if;
         Unmake_Move (S.Root, Legal.Items (I), U);
         S.Nodes := S.Nodes + 1;
         exit when S.Mate_In_One > 0;
      end loop;
      if S.Mate_In_One > 0 then
         S.Best_Depth := 1;
         S.Best_Scores (S.Mate_In_One) := Mate_Value - 1;
         S.Best_Exact (S.Mate_In_One) := True;
         S.Done := True;
      end if;
   end Start;

   ----------
   -- Stop --
   ----------

   procedure Stop (S : in out Search_State) is
   begin
      if S.Best_Depth = 0 then
         S.Best_Depth := S.Depth;
         S.Best_Scores := S.Scores;
         S.Best_Exact := S.Exact;
         S.Best_Replies := S.Replies;
         S.Best_Has_Reply := S.Has_Reply;
         if (for all I in 1 .. S.Legal.Count => not S.Best_Exact (I)) then
            S.Best_Exact (S.Order (1)) := True;
         end if;
      end if;
      S.Done := True;
   end Stop;

   ----------
   -- Step --
   ----------

   procedure Step
     (S : in out Search_State; Keys : Key_History; Slice : Natural)
   is
      Aborted    : Boolean := False;
      Move_Nodes : Natural := 0;

      function Repetitions (P : Position; Ply : Natural) return Positive is
         Reps : Positive := 1;
         D    : Natural := 2;
         K    : Unsigned_64;
      begin
         while D <= P.Halfmove loop
            if D <= Ply then
               K := S.Path (Ply - D);
            elsif D - Ply <= S.Hist_Plies then
               K := Keys (S.Hist_Plies - (D - Ply));
            else
               exit;
            end if;
            if K = P.Key then
               Reps := Reps + 1;
            end if;
            D := D + 2;
         end loop;
         return Reps;
      end Repetitions;

      function Draw_Value (To_Move : Color) return Integer is
        (if not S.Has_Ahead then 0
         elsif To_Move = S.Ahead then -(S.W (Draw) / 100)
         else S.W (Draw) / 100);

      function Node
        (P : in out Position; Depth : Integer; Alpha_In, Beta : Integer;
         Ply : Natural; Bonus : Integer; Last : Last_Move;
         Best : out Move; Has_Best : out Boolean;
         Can_Null : Boolean := True) return Integer
      is
         L      : Move_List;
         In_Chk : Boolean;
         Reps   : Positive;
         Alpha  : Integer := Alpha_In;
         Best_V : Integer;
         Q_Search : constant Boolean := Depth <= 0;
         Mover  : constant Color := Opponent (P.Side);

         function Leaf (R : Positive) return Integer is
            King_N : Natural := 0;
            V      : Term_Values;
            Sc     : Integer;
            Ctx    : Move_Context;
         begin
            for J in 1 .. L.Count loop
               if L.Items (J).From = P.Kings (P.Side) then
                  King_N := King_N + 1;
               end if;
            end loop;
            Ctx := (Us => Mover, Moved_Kind => Last.Kind, Was_Capture => Last.Capture,
                    Was_Promotion => Last.Promotion,
                    Own_Move_No => (if Mover = White then P.Fullmove
                                    else Integer'Max (1, P.Fullmove - 1)),
                    Replies => L.Count, King_Replies => King_N,
                    Gives_Check => In_Chk, Repetitions => R);
            Evaluate (P, Ctx, S.W, V, Sc);
            return Bonus - Sc;
         end Leaf;

         Last_MB : Integer;
         Keys_O  : Key_Array;
         TT_Move : Move := No_Move;
         Has_TT_Move : Boolean := False;
         Done_M  : array (1 .. Max_Moves) of Boolean := [others => False];
         Searched : Natural := 0;
         Draws_In : constant Natural := S.Draw_Hits;   --  a contempt draw below: no TT store
         U       : Undo_Info;
      begin
         Best := No_Move;
         Has_Best := False;
         S.Nodes := S.Nodes + 1;
         Move_Nodes := Move_Nodes + 1;
         if S.Depth > 2 and then (Move_Nodes > S.Root_Limit or else S.Nodes > S.Node_Limit) then
            Aborted := True;
            return 0;
         end if;
         S.Path (Ply) := P.Key;
         Generate_Legal (P, L);
         In_Chk := In_Check (P, P.Side);
         if L.Count = 0 and then In_Chk then
            return -(Mate_Value - Ply);
         end if;
         --  v0.9: every draw scores the same, from the root's view: 0 when
         --  nobody is ahead there, else -Draw weight for the side ahead and
         --  +Draw weight for the other side; never material or other terms.
         --  Stalemate and dead positions (only possible right after a
         --  capture) depend on the position only.
         if L.Count = 0 or else (Last.Capture and then Chess.Rules.Is_Dead (P)) then
            return Draw_Value (P.Side);
         end if;
         Reps := Repetitions (P, Ply);
         if Reps >= 2 or else P.Halfmove >= 100 then
            --  A repetition (the opponent can claim the third one) or the
            --  50-move rule depends on the path: no TT store above it.
            S.Draw_Hits := S.Draw_Hits + 1;
            return Draw_Value (P.Side);
         end if;
         --  Transposition table (main search only).
         if S.Use_TT and then not Q_Search then
            declare
               E : TT_Entry renames S.TT (Slot (P.Key));
            begin
               if E.Bound /= Empty_Slot and then E.Key = P.Key then
                  TT_Move := E.Best;
                  Has_TT_Move := E.Best /= No_Move;
                  if E.Depth >= Depth then
                     declare
                        V : constant Integer := From_TT (E.Score, Ply);
                     begin
                        if E.Bound = Exact_Bound
                          or else (E.Bound = Lower_Bound and then V >= Beta)
                          or else (E.Bound = Upper_Bound and then V <= Alpha)
                        then
                           S.TT_Hits := S.TT_Hits + 1;
                           Best := E.Best;
                           Has_Best := Has_TT_Move;
                           return V;
                        end if;
                     end;
                  end if;
               end if;
            end;
         end if;
         Last_MB := Move_Bonus (S.W, Last.Kind, Last.Capture, In_Chk, Last.Promotion);
         if Q_Search and then not In_Chk then
            Best_V := Leaf (Reps);
            if Best_V >= Beta or else Ply >= Max_Ply - 1 then
               return Best_V;
            end if;
            Alpha := Integer'Max (Alpha, Best_V);
         elsif Ply >= Max_Ply - 1 then
            return Leaf (Reps);
         else
            Best_V := -Infinity;
         end if;
         --  Null-move pruning: if passing still fails high at reduced depth,
         --  so will a real move. Not in check, not after a null move, not
         --  near mate bounds, and never with only king and pawns (zugzwang).
         if Null_Move_Allowed (S, P, Depth, Beta, Can_Null, In_Chk)
           and then Leaf (Reps) >= Beta
         then
            declare
               Saved : constant Position := P;
               R_Null : constant Natural := Null_Reduction (Depth);
               V      : Integer;
               NR     : Move;
               NHas   : Boolean;
            begin
               if P.Has_EP and then Is_On_Board (P.EP) then
                  P.Key := P.Key xor Chess.Zobrist.EP_Key (File_Of (P.EP));
               end if;
               P.Has_EP := False;
               P.Key := P.Key xor Chess.Zobrist.Side_Key;
               if P.Side = Black then
                  P.Fullmove := Fullmove_Count'Min (Fullmove_Count'Last, P.Fullmove + 1);
               end if;
               P.Side := Opponent (P.Side);
               P.Halfmove := 0;      --  no repetition across a null move
               V := -Node (P, Depth - 1 - R_Null, -Beta, -Beta + 1, Ply + 1,
                           Last_MB - Bonus, Null_Info, NR, NHas, Can_Null => False);
               P := Saved;
               if Aborted then
                  return 0;
               end if;
               if V >= Beta then
                  S.Null_Cuts := S.Null_Cuts + 1;
                  return Beta;
               end if;
            end;
         end if;
         for J in 1 .. L.Count loop
            Keys_O (J) := Order_Key (P, L.Items (J));
            if Has_TT_Move and then L.Items (J) = TT_Move then
               Keys_O (J) := TT_Move_Key;
            elsif Keys_O (J) = 0 then
               if L.Items (J) = S.Killers (Ply) (1) then
                  Keys_O (J) := Killer_1_Key;
               elsif L.Items (J) = S.Killers (Ply) (2) then
                  Keys_O (J) := Killer_2_Key;
               else
                  Keys_O (J) := S.History (P.Side, L.Items (J).From, L.Items (J).To);
               end if;
            end if;
         end loop;
         loop
            --  Next move by order key (selection, stable).
            declare
               Pick : Natural := 0;
            begin
               for J in 1 .. L.Count loop
                  if not Done_M (J)
                    and then Searched_Here (S, P, L.Items (J), Q_Search, In_Chk)
                    and then (Pick = 0 or else Keys_O (J) > Keys_O (Pick))
                  then
                     Pick := J;
                  end if;
               end loop;
               exit when Pick = 0;
               Done_M (Pick) := True;
               Searched := Searched + 1;
               declare
                  M     : constant Move := L.Items (Pick);
                  Info  : constant Last_Move := Info_Of (P, M);
                  R     : Move;
                  Has_R : Boolean;
                  V     : Integer;
                  Red   : Natural := 0;
                  Ext   : constant Natural := Extension (S, P, M, Q_Search, Ply);
                  D1    : constant Integer := Depth - 1 + Ext;
               begin
                  Make_Move (P, M, U);
                  if S.Pruning and then not Q_Search and then Searched > 1 then
                     --  Principal variation search: later moves get a null
                     --  window first; late quiet moves may be reduced.
                     Red := Late_Move_Reduction (S, Depth, Searched, In_Chk, Ext, Keys_O (Pick), M, P);
                     V := -Node (P, D1 - Red, -Alpha - 1, -Alpha, Ply + 1,
                                 Last_MB - Bonus, Info, R, Has_R);
                     if not Aborted and then V > Alpha and then Red > 0 then
                        V := -Node (P, D1, -Alpha - 1, -Alpha, Ply + 1,
                                    Last_MB - Bonus, Info, R, Has_R);
                     end if;
                     if not Aborted and then V > Alpha and then V < Beta then
                        V := -Node (P, D1, -Beta, -Alpha, Ply + 1,
                                    Last_MB - Bonus, Info, R, Has_R);
                     end if;
                  else
                     V := -Node (P, D1, -Beta, -Alpha, Ply + 1, Last_MB - Bonus, Info, R, Has_R);
                  end if;
                  Unmake_Move (P, M, U);
                  if Aborted then
                     return 0;
                  end if;
                  if V > Best_V then
                     Best_V := V;
                     Best := M;
                     Has_Best := True;
                  end if;
                  if V > Alpha then
                     Alpha := V;
                  end if;
                  if Alpha >= Beta then
                     if not Is_Noisy (M) then
                        if S.Killers (Ply) (1) /= M then
                           S.Killers (Ply) (2) := S.Killers (Ply) (1);
                           S.Killers (Ply) (1) := M;
                        end if;
                        if not Q_Search then
                           S.History (P.Side, M.From, M.To) :=
                             Natural'Min (Max_History_Key,
                                          S.History (P.Side, M.From, M.To) + Depth * Depth);
                        end if;
                     end if;
                     exit;
                  end if;
               end;
            end;
         end loop;
         if S.Use_TT and then not Q_Search and then Depth <= Max_Depth
           and then S.Draw_Hits = Draws_In
         then
            declare
               E : TT_Entry renames S.TT (Slot (P.Key));
            begin
               if E.Bound = Empty_Slot or else E.Key /= P.Key or else E.Depth <= Depth then
                  E := (Key   => P.Key, Depth => Depth,
                        Bound => (if Best_V <= Alpha_In then Upper_Bound
                                  elsif Best_V >= Beta then Lower_Bound
                                  else Exact_Bound),
                        Score => To_TT (Best_V, Ply),
                        Best  => (if Has_Best then Best else No_Move));
               end if;
            end;
         end if;
         return Best_V;
      end Node;

      procedure Finish_Iteration is
         Best   : Integer := -Infinity;
         Iter   : constant Natural := S.Nodes - S.Iter_Start;
         Key    : Key_Array;
      begin
         S.Best_Depth := S.Depth;
         S.Best_Scores := S.Scores;
         S.Best_Exact := S.Exact;
         S.Best_Replies := S.Replies;
         S.Best_Has_Reply := S.Has_Reply;
         Scale_History (S.History, 2);      --  age the history
         for I in 1 .. S.Legal.Count loop
            Key (I) := (if S.Exact (I) then S.Scores (I) else -Infinity + S.Scores (I) / 4);
            if S.Exact (I) then
               Best := Integer'Max (Best, S.Scores (I));
            end if;
         end loop;
         --  Next iteration searches the best moves first (stable sort).
         Sort_Order (S.Order, S.Legal.Count, Key);
         if S.Depth >= S.Depth_Limit or else S.Legal.Count = 1
           or else Is_Mate_Score (Best)
           or else S.Nodes + 3 * Iter > S.Budget
         then
            S.Done := True;
         else
            S.Depth := S.Depth + 1;
            S.Next := 1;
            S.Iter_Start := S.Nodes;
            S.Exact := [others => False];
            S.Has_Reply := [others => False];
         end if;
      end Finish_Iteration;

      Start_Nodes : constant Natural := S.Nodes;
   begin
      while not S.Done and then S.Nodes - Start_Nodes < Slice loop
         if S.Next > S.Legal.Count then
            Finish_Iteration;
         else
            declare
               I       : constant Move_Count := S.Order (S.Next);
               M       : constant Move := S.Legal.Items (I);
               Info    : constant Last_Move := Info_Of (S.Root, M);
               N_Exact : Natural := 0;
               Third   : Integer := -Infinity;
               Alpha   : Integer;
               V       : Integer;
               U       : Undo_Info;
               R       : Move;
               Has_R   : Boolean;
               Ext     : Natural;
            begin
               --  Window: exact scores for anything that can still be in
               --  the top three (ties included).
               for K in 1 .. S.Next - 1 loop
                  if S.Exact (S.Order (K)) then
                     N_Exact := N_Exact + 1;
                  end if;
               end loop;
               if N_Exact >= Max_Cands then
                  declare
                     Top : array (1 .. Max_Cands) of Integer := [others => -Infinity];
                  begin
                     for K in 1 .. S.Next - 1 loop
                        if S.Exact (S.Order (K)) then
                           declare
                              X : Integer := S.Scores (S.Order (K));
                              T : Integer;
                           begin
                              for J in Top'Range loop
                                 if X > Top (J) then
                                    T := Top (J);
                                    Top (J) := X;
                                    X := T;
                                 end if;
                              end loop;
                           end;
                        end if;
                     end loop;
                     Third := Top (Max_Cands);
                  end;
               end if;
               Alpha := (if N_Exact >= Max_Cands then Third - 1 else -Infinity);
               S.Path (0) := S.Root.Key;
               Move_Nodes := 0;
               Ext := Extension (S, S.Root, M, Q_Search => False, Ply => 0);
               Make_Move (S.Root, M, U);
               V := -Node (S.Root, S.Depth - 1 + Ext, -Infinity, -Alpha, 1, 0, Info, R, Has_R);
               Unmake_Move (S.Root, M, U);
               if Aborted then
                  Stop (S);
               else
                  S.Scores (I) := V;
                  S.Exact (I) := V > Alpha;
                  S.Replies (I) := R;
                  S.Has_Reply (I) := Has_R;
                  S.Next := S.Next + 1;
               end if;
            end;
         end if;
      end loop;
   end Step;

   -------------
   -- Ranking --
   -------------

   procedure Ranking (S : Search_State; R : out Ranked; Count : out Move_Count) is
   begin
      R := [others => 0];
      Count := 0;
      for I in 1 .. S.Legal.Count loop
         if S.Best_Exact (I) then
            declare
               J : Natural := Count + 1;
            begin
               while J > 1 and then S.Best_Scores (R (J - 1)) < S.Best_Scores (I) loop
                  R (J) := R (J - 1);
                  J := J - 1;
               end loop;
               R (J) := I;
               Count := Count + 1;
            end;
         end if;
      end loop;
   end Ranking;

end Chess.Search;
