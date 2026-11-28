with Chess.Types; use Chess.Types;
with Chess.Board;
with Chess.Notation;
with Chess.Movegen;
with Chess.Fitness; use Chess.Fitness;
with Chess.Game;
with Chess.Search;
use type Chess.Game.Status_Kind;

package body Chess.API is

   --  The one game owned by the API. Set by Init / New_Game.
   G : Chess.Game.Game_State;

   Text : aliased String (1 .. Chess.Board.Max_FEN) := [others => ' '];

   function On_Board (Sq : Integer_32) return Boolean is
     (Sq in 0 .. 127 and then Is_On_Board (Square (Sq)));

   function Clamp (V, Lo, Hi : Integer_32) return Integer_32 is
     (Integer_32'Max (Lo, Integer_32'Min (Hi, V)));

   procedure Init is
   begin
      G.External := False;
      G.Fixed_Nodes := 0;
      Chess.Game.New_Game (G, 1, 10 * 60 * 1_000);
   end Init;

   procedure New_Game (Seed : Integer_32; Base_Ms : Integer_32) is
   begin
      Chess.Game.New_Game
        (G, Unsigned_64 (Unsigned_32'Mod (Seed)),
         Natural (Clamp (Base_Ms, 1_000, Chess.Game.Max_Clock)));
   end New_Game;

   function Piece_At (Sq : Integer_32) return Integer_32 is
     (if On_Board (Sq) then Piece'Pos (G.View.Cells (Square (Sq))) else -1);

   function Side_To_Move return Integer_32 is (Color'Pos (G.View.Side));

   function In_Check return Integer_32 is
     (if Chess.Movegen.In_Check (G.View, G.View.Side) then 1 else 0);

   function King_Square (Side : Integer_32) return Integer_32 is
     (Integer_32 (G.View.Kings (if Side = 0 then White else Black)));

   function Fen_Len return Integer_32 is
      F : constant Chess.Board.FEN_Text := Chess.Board.Get_FEN (G.View);
   begin
      for K in 1 .. F.Len loop
         Text (K) := F.Data (K);
      end loop;
      return Integer_32 (F.Len);
   end Fen_Len;

   function SAN (N : Integer_32) return Integer_32 is
   begin
      if N < 1 or else N > Integer_32 (G.Plies) then
         return 0;
      end if;
      declare
         S : constant Chess.Notation.SAN_Text := G.SANs (Positive (N));
      begin
         for K in 1 .. S.Len loop
            Text (K) := S.Data (K);
         end loop;
         return Integer_32 (S.Len);
      end;
   end SAN;

   function Text_Ptr return System.Address is (Text'Address);

   function Hash_Hi return Unsigned_32 is
     (Unsigned_32 (Shift_Right (G.View.Key, 32)));

   function Hash_Lo return Unsigned_32 is
     (Unsigned_32 (G.View.Key and 16#FFFF_FFFF#));

   function Version return Integer_32 is
     (Version_Major * 100 + Version_Minor);

   procedure Set_Auto_Resign (On : Integer_32) is
   begin
      Chess.Game.Set_Auto_Resign (G, On /= 0);
   end Set_Auto_Resign;

   function Auto_Resign return Integer_32 is (if G.Auto_Resign then 1 else 0);

   procedure Set_Debug (On : Integer_32) is
   begin
      Chess.Game.Set_Debug (G, On /= 0);
   end Set_Debug;

   function Debug return Integer_32 is (if G.Debug then 1 else 0);

   function Take_End return Integer_32 is
      Due : Boolean;
   begin
      Chess.Game.Take_End (G, Due);
      return (if Due then 1 else 0);
   end Take_End;

   function Resign_Side return Integer_32 is
     (Integer_32 (Chess.Game.Human_Resign_Side (G)));

   function Resign return Integer_32 is
   begin
      if Chess.Game.Human_Resign_Side (G) < 0 then
         return 0;
      end if;
      Chess.Game.Resign_Human (G);
      return 1;
   end Resign;

   function Resign_Count return Integer_32 is (Integer_32 (G.Resign_N));

   function Resign_Score (K : Integer_32) return Integer_32 is
     (if K >= 1 and then K <= Integer_32 (G.Resign_N)
      then Integer_32 (G.Resign_Scores (Positive (K))) else 0);

   function Resign_By_Auto return Integer_32 is (if G.Resign_Auto then 1 else 0);

   procedure Set_Auto (Side : Integer_32; On : Integer_32) is
   begin
      Chess.Game.Set_Auto (G, (if Side = 0 then White else Black), On /= 0);
   end Set_Auto;

   function Toggle_Run return Integer_32 is
   begin
      Chess.Game.Toggle_Run (G);
      return Running;
   end Toggle_Run;

   function Running return Integer_32 is (if G.Running then 1 else 0);

   function Tick (Ms : Integer_32) return Integer_32 is
      Changed : Boolean;
   begin
      Chess.Game.Tick (G, Natural (Clamp (Ms, 0, Chess.Game.Max_Tick)), Changed);
      return (if Changed then 1 else 0);
   end Tick;

   function Click (Sq : Integer_32) return Integer_32 is
      Changed : Boolean;
   begin
      if not On_Board (Sq) then
         return 0;
      end if;
      Chess.Game.Click (G, Square (Sq), Changed);
      return (if Changed then 1 else 0);
   end Click;

   function Selected return Integer_32 is (Integer_32 (G.Selected));

   function Is_Target (Sq : Integer_32) return Integer_32 is
     (if On_Board (Sq) and then Chess.Game.Is_Target (G, Square (Sq)) then 1 else 0);

   function Clock (Side : Integer_32) return Integer_32 is
     (Integer_32 (G.Clock (if Side = 0 then White else Black)));

   function Status return Integer_32 is
     (Chess.Game.Status_Kind'Pos (G.Status));

   function Plies return Integer_32 is (Integer_32 (G.Plies));

   function Result return Integer_32 is
     (Chess.Game.Result_Kind'Pos (Chess.Game.Result_Of (G.Status)));

   function Can_Claim return Integer_32 is
     (if Chess.Game.Can_Claim (G) then 1 else 0);

   procedure Claim is
   begin
      Chess.Game.Claim_Draw (G);
   end Claim;

   function Pending_Promotion return Integer_32 is (Integer_32 (G.Promo_To));

   function Promote (Choice : Integer_32) return Integer_32 is
      Changed : Boolean := False;
   begin
      if Choice in 1 .. 4 then
         Chess.Game.Promote
           (G, (case Choice is when 1 => Queen, when 2 => Rook,
                               when 3 => Bishop, when others => Knight), Changed);
      end if;
      return (if Changed then 1 else 0);
   end Promote;

   function Side_Of (Side : Integer_32) return Color is
     (if Side = 0 then White else Black);

   function Term_Count return Integer_32 is (Term'Pos (Term'Last) + 1);

   function Valid_Term (T : Integer_32) return Boolean is
     (T in 0 .. Term_Count - 1);

   function Weight (Side : Integer_32; T : Integer_32) return Integer_32 is
     (if Valid_Term (T) then Integer_32 (G.W (Side_Of (Side)) (Term'Val (T))) else 0);

   function Weights_Hash_Hi (Side : Integer_32) return Unsigned_32 is
     (Unsigned_32 (Shift_Right (Hash (G.W (Side_Of (Side))), 32)));

   function Weights_Hash_Lo (Side : Integer_32) return Unsigned_32 is
     (Unsigned_32 (Hash (G.W (Side_Of (Side))) and 16#FFFF_FFFF#));

   function Valid_Ply (N : Integer_32) return Boolean is
     (N >= 1 and then N <= Integer_32 (G.Plies));

   function Ply_Think (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).Think_Ms) else 0);

   function Ply_Auto (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) and then G.Infos (Positive (N)).Auto then 1 else 0);

   function Ply_Legal (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).N_Legal) else 0);

   function Ply_Score (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).Score) else 0);

   function Ply_Term (N : Integer_32; T : Integer_32) return Integer_32 is
     (if Valid_Ply (N) and then Valid_Term (T)
      then Integer_32 (G.Infos (Positive (N)).Values (Term'Val (T))) else 0);

   function Ply_Cands (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).N_Cands) else 0);

   function Valid_Cand (N, K : Integer_32) return Boolean is
     (Valid_Ply (N) and then K >= 1 and then K <= Integer_32 (G.Infos (Positive (N)).N_Cands));

   function Ply_Cand_SAN (N : Integer_32; K : Integer_32) return Integer_32 is
   begin
      if not Valid_Cand (N, K) then
         return 0;
      end if;
      declare
         S : constant Chess.Notation.SAN_Text :=
           G.Infos (Positive (N)).Cands (Positive (K)).SAN;
      begin
         for J in 1 .. S.Len loop
            Text (J) := S.Data (J);
         end loop;
         return Integer_32 (S.Len);
      end;
   end Ply_Cand_SAN;

   function Put_Text (S : Chess.Notation.SAN_Text) return Integer_32 is
   begin
      for J in 1 .. S.Len loop
         Text (J) := S.Data (J);
      end loop;
      return Integer_32 (S.Len);
   end Put_Text;

   function Ply_Cand_Reply (N : Integer_32; K : Integer_32) return Integer_32 is
     (if Valid_Cand (N, K) then Put_Text (G.Infos (Positive (N)).Cands (Positive (K)).Reply) else 0);

   function Ply_Depth (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).Depth) else 0);

   function Ply_Nodes (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).Nodes) else 0);

   function Thinking return Boolean is
     (G.Search.Active and then G.Status = Chess.Game.Ongoing
      and then G.Auto (G.Current.Side));

   function Think_Active return Integer_32 is (if Thinking then 1 else 0);

   function Think_Depth return Integer_32 is
     (if Thinking then Integer_32 (G.Search.Best_Depth) else 0);

   function Think_Nodes return Integer_32 is
     (if Thinking then Integer_32 (G.Search.Nodes) else 0);

   --  Best root move of the last completed iteration, or 0.
   function Think_Index return Natural is
      R : Chess.Search.Ranked;
      N : Natural;
   begin
      if not Thinking or else G.Search.Best_Depth = 0 then
         return 0;
      end if;
      Chess.Search.Ranking (G.Search, R, N);
      return R (1);
   end Think_Index;

   function Think_Best return Integer_32 is
      I : constant Natural := Think_Index;
      T : Chess.Notation.SAN_Text;
   begin
      if I = 0 then
         return 0;
      end if;
      Chess.Notation.To_SAN (G.Current, G.Legal, G.Legal.Items (I), T);
      return Put_Text (T);
   end Think_Best;

   function Think_Reply return Integer_32 is
      I : constant Natural := Think_Index;
      T : Chess.Notation.SAN_Text;
      U : Chess.Movegen.Undo_Info;
      L : Chess.Movegen.Move_List;
   begin
      if I = 0 or else not G.Search.Best_Has_Reply (I) then
         return 0;
      end if;
      Chess.Movegen.Make_Move (G.Current, G.Legal.Items (I), U);
      Chess.Movegen.Generate_Legal (G.Current, L);
      Chess.Notation.To_SAN (G.Current, L, G.Search.Best_Replies (I), T);
      Chess.Movegen.Unmake_Move (G.Current, G.Legal.Items (I), U);
      return Put_Text (T);
   end Think_Reply;

   function Think_Score return Integer_32 is
      I : constant Natural := Think_Index;
   begin
      return (if I = 0 then 0 else Integer_32 (G.Search.Best_Scores (I)));
   end Think_Score;

   function Ply_Cand_Score (N : Integer_32; K : Integer_32) return Integer_32 is
     (if Valid_Cand (N, K) then Integer_32 (G.Infos (Positive (N)).Cands (Positive (K)).Score) else 0);

   function View_Ply return Integer_32 is (Integer_32 (G.View_Ply));

   procedure Navigate (Cmd : Integer_32) is
   begin
      if Cmd in 0 .. 3 then
         Chess.Game.Navigate (G, Chess.Game.Nav_Command'Val (Cmd));
      end if;
   end Navigate;

   procedure Navigate_To (N : Integer_32) is
   begin
      Chess.Game.Navigate_To (G, Natural (Integer_32'Max (0, Integer_32'Min (N, 100_000))));
   end Navigate_To;

   function Last_From return Integer_32 is
     (if G.View_Ply = 0 then -1 else Integer_32 (G.Moves (G.View_Ply).From));

   function Last_To return Integer_32 is
     (if G.View_Ply = 0 then -1 else Integer_32 (G.Moves (G.View_Ply).To));

   function Legal_Count return Integer_32 is (Integer_32 (G.Legal.Count));

   function Seed return Integer_32 is
     (Integer_32 (G.Seed and 16#7FFF_FFFF#));


   procedure Set_External (On : Integer_32) is
   begin
      G.External := On /= 0;
      G.Search.Active := False;
   end Set_External;

   procedure Set_Fixed_Nodes (N : Integer_32) is
   begin
      G.Fixed_Nodes := (if N > 0 then Natural (N) else 0);
   end Set_Fixed_Nodes;

   function Think_Pending return Integer_32 is
     (if G.External and then G.Running and then Thinking and then not G.Search.Done
      then 1 else 0);

   function Think_Budget return Integer_32 is (Integer_32 (Chess.Game.Think_Budget (G)));

   function Think_Target_Ms return Integer_32 is (Integer_32 (Chess.Game.Think_Target_Ms (G)));
   function Think_Hard_Ms return Integer_32 is (Integer_32 (Chess.Game.Think_Hard_Ms (G)));

   function Encode (M : Move) return Integer_32 is
     (Integer_32 (M.From) + 128 * Integer_32 (M.To)
      + 16_384 * Integer_32 (Move_Kind'Pos (M.Kind))
      + 131_072 * Integer_32 (Piece'Pos (M.Promo)));

   function Decode (Code : Integer_32; M : out Move) return Boolean is
      F : constant Integer_32 := Code mod 128;
      T : constant Integer_32 := (Code / 128) mod 128;
      K : constant Integer_32 := (Code / 16_384) mod 8;
      P : constant Integer_32 := Code / 131_072;
   begin
      if Code < 0 or else K > Move_Kind'Pos (Move_Kind'Last)
        or else P > Piece'Pos (Piece'Last)
        or else not Is_On_Board (Square (F)) or else not Is_On_Board (Square (T))
      then
         return False;
      end if;
      M := (From => Square (F), To => Square (T),
            Kind => Move_Kind'Val (K), Promo => Piece'Val (P));
      return True;
   end Decode;

   function Move_Code (N : Integer_32) return Integer_32 is
     (if N >= 1 and then N <= Integer_32 (G.Plies) then Encode (G.Moves (Positive (N))) else -1);

   function Play_Code (Code : Integer_32) return Integer_32 is
      M : Move;
      I : Chess.Movegen.Move_Count;
   begin
      if not Decode (Code, M) or else G.Status /= Chess.Game.Ongoing
        or else G.Plies = Chess.Game.Max_Plies
      then
         return 0;
      end if;
      I := Chess.Movegen.Find (G.Legal, M.From, M.To, M.Promo);
      if I = 0 then
         return 0;
      end if;
      Chess.Game.Play (G, I);
      return 1;
   end Play_Code;

   function Search_Start (Budget, Node_Limit : Integer_32) return Integer_32 is
   begin
      if G.Legal.Count = 0 then
         return 1;
      end if;
      Chess.Search.Start (G.Search, G.Current, G.Legal, G.W (G.Current.Side), G.Plies,
                          Natural (Integer_32'Max (0, Budget)));
      Chess.Search.Set_Limits (G.Search, Natural (Integer_32'Max (0, Budget)),
                               Natural (Integer_32'Max (0, Node_Limit)), Natural'Last);
      return (if G.Search.Done then 1 else 0);
   end Search_Start;

   function Search_Step (Slice : Integer_32) return Integer_32 is
   begin
      if G.Search.Active and then not G.Search.Done then
         Chess.Search.Step (G.Search, G.Keys, Natural (Integer_32'Max (1, Slice)));
      end if;
      return (if G.Search.Done then 1 else 0);
   end Search_Step;

   procedure Search_Limits (Budget, Node_Limit : Integer_32) is
   begin
      Chess.Search.Set_Limits (G.Search, Natural (Integer_32'Max (0, Budget)),
                               Natural (Integer_32'Max (0, Node_Limit)), Natural'Last);
   end Search_Limits;

   function Valid_Root (I : Integer_32) return Boolean is
     (I >= 1 and then I <= Integer_32 (G.Search.Legal.Count));

   function Result_Count return Integer_32 is (Integer_32 (G.Search.Legal.Count));
   function Result_Score (I : Integer_32) return Integer_32 is
     (if Valid_Root (I) then Integer_32 (G.Search.Best_Scores (Positive (I))) else 0);
   function Result_Exact (I : Integer_32) return Integer_32 is
     (if Valid_Root (I) and then G.Search.Best_Exact (Positive (I)) then 1 else 0);
   function Result_Reply (I : Integer_32) return Integer_32 is
     (if Valid_Root (I) and then G.Search.Best_Has_Reply (Positive (I))
      then Encode (G.Search.Best_Replies (Positive (I))) else -1);
   function Result_Depth return Integer_32 is (Integer_32 (G.Search.Best_Depth));
   function Result_Nodes return Integer_32 is (Integer_32 (G.Search.Nodes));
   function Result_TT_Hits return Integer_32 is (Integer_32 (G.Search.TT_Hits));

   procedure Result_Set (I, Score, Exact, Reply : Integer_32) is
      M : Move;
   begin
      if Think_Pending = 1 and then Valid_Root (I) then
         G.Search.Best_Scores (Positive (I)) := Integer (Score);
         G.Search.Best_Exact (Positive (I)) := Exact /= 0;
         G.Search.Best_Has_Reply (Positive (I)) := Decode (Reply, M);
         if G.Search.Best_Has_Reply (Positive (I)) then
            G.Search.Best_Replies (Positive (I)) := M;
         end if;
      end if;
   end Result_Set;

   function Result_Finish (Count, Depth, Nodes : Integer_32) return Integer_32 is
   begin
      if Think_Pending = 0 or else Count /= Integer_32 (G.Search.Legal.Count)
        or else Depth < 1
        or else (for all I in 1 .. G.Search.Legal.Count => not G.Search.Best_Exact (I))
      then
         return 0;
      end if;
      G.Search.Best_Depth := Natural (Depth);
      G.Search.Nodes := Natural (Integer_32'Max (0, Nodes));
      G.Search.Done := True;
      return 1;
   end Result_Finish;

end Chess.API;
