with Chess.Zobrist;

package body Chess.Movegen is

   use type Interfaces.Unsigned_64;

   type Offsets is array (Positive range <>) of Integer;
   Knight_Steps : constant Offsets := [33, 31, 18, 14, -33, -31, -18, -14];
   King_Steps   : constant Offsets := [1, 15, 16, 17, -1, -15, -16, -17];
   Bishop_Dirs  : constant Offsets := [15, 17, -15, -17];
   Rook_Dirs    : constant Offsets := [1, 16, -1, -16];

   function Valid (X : Integer) return Boolean is
     (X in 0 .. 127 and then Is_On_Board (Square (X)));

   -----------------
   -- Is_Attacked --
   -----------------

   function Is_Attacked (P : Position; S : Square; By : Color) return Boolean is
      Base : constant Integer := Integer (S);

      function Has (X : Integer; Q : Piece) return Boolean is
        (Valid (X) and then P.Cells (Square (X)) = Q);

      function Slides (Dirs : Offsets; A, B : Piece_Kind) return Boolean is
         X : Integer;
      begin
         for D of Dirs loop
            X := Base + D;
            while Valid (X) loop
               if P.Cells (Square (X)) /= Empty then
                  if Color_Of (P.Cells (Square (X))) = By
                    and then Kind_Of (P.Cells (Square (X))) in A | B
                  then
                     return True;
                  end if;
                  exit;
               end if;
               X := X + D;
            end loop;
         end loop;
         return False;
      end Slides;
   begin
      if By = White then
         if Has (Base - 15, W_Pawn) or else Has (Base - 17, W_Pawn) then
            return True;
         end if;
      else
         if Has (Base + 15, B_Pawn) or else Has (Base + 17, B_Pawn) then
            return True;
         end if;
      end if;
      for D of Knight_Steps loop
         if Has (Base + D, Make_Piece (By, Knight)) then
            return True;
         end if;
      end loop;
      for D of King_Steps loop
         if Has (Base + D, Make_Piece (By, King)) then
            return True;
         end if;
      end loop;
      return Slides (Bishop_Dirs, Bishop, Queen)
        or else Slides (Rook_Dirs, Rook, Queen);
   end Is_Attacked;

   ---------------------
   -- Generate_Pseudo --
   ---------------------

   procedure Generate_Pseudo (P : Position; L : out Move_List) is
      Us   : constant Color := P.Side;
      Them : constant Color := Opponent (Us);

      procedure Add (F, T : Square; K : Move_Kind; Pr : Piece := Empty) is
      begin
         pragma Assert (L.Count < Max_Moves);
         L.Count := L.Count + 1;
         L.Items (L.Count) := (From => F, To => T, Kind => K, Promo => Pr);
      end Add;

      procedure Add_Pawn (F, T : Square; K : Move_Kind) is
      begin
         if Rank_Of (T) in 0 | 7 then
            for PK in reverse Knight .. Queen loop
               Add (F, T, K, Make_Piece (Us, PK));
            end loop;
         else
            Add (F, T, K);
         end if;
      end Add_Pawn;

      function Empty_At (X : Integer) return Boolean is
        (P.Cells (Square (X)) = Empty)
        with Pre => Valid (X);

      procedure Steps (F : Square; Dirs : Offsets; Slide : Boolean) is
         X : Integer;
      begin
         for D of Dirs loop
            X := Integer (F) + D;
            while Valid (X) loop
               if Empty_At (X) then
                  Add (F, Square (X), Quiet);
               else
                  if Color_Of (P.Cells (Square (X))) = Them then
                     Add (F, Square (X), Capture);
                  end if;
                  exit;
               end if;
               exit when not Slide;
               X := X + D;
            end loop;
         end loop;
      end Steps;

      procedure Castles (F : Square) is
         B : constant Integer := (if Us = White then 0 else 112);
         R : constant Piece := Make_Piece (Us, Rook);
         KS : constant Boolean :=
           (if Us = White then P.Castling.White_King_Side else P.Castling.Black_King_Side);
         QS : constant Boolean :=
           (if Us = White then P.Castling.White_Queen_Side else P.Castling.Black_Queen_Side);
      begin
         if Integer (F) /= B + 4 or else Is_Attacked (P, F, Them) then
            return;
         end if;
         if KS and then Empty_At (B + 5) and then Empty_At (B + 6)
           and then P.Cells (Square (B + 7)) = R
           and then not Is_Attacked (P, Square (B + 5), Them)
           and then not Is_Attacked (P, Square (B + 6), Them)
         then
            Add (F, Square (B + 6), Castle_King);
         end if;
         if QS and then Empty_At (B + 3) and then Empty_At (B + 2)
           and then Empty_At (B + 1)
           and then P.Cells (Square (B)) = R
           and then not Is_Attacked (P, Square (B + 3), Them)
           and then not Is_Attacked (P, Square (B + 2), Them)
         then
            Add (F, Square (B + 2), Castle_Queen);
         end if;
      end Castles;

      Fwd : constant Integer := (if Us = White then 16 else -16);
      Start_Rank : constant Rank_Index := (if Us = White then 1 else 6);
      X : Integer;
   begin
      L.Count := 0;
      for S in Square loop
         if Is_On_Board (S) and then P.Cells (S) /= Empty
           and then Color_Of (P.Cells (S)) = Us
         then
            case Kind_Of (P.Cells (S)) is
               when Pawn =>
                  X := Integer (S) + Fwd;
                  if Valid (X) and then Empty_At (X) then
                     Add_Pawn (S, Square (X), Quiet);
                     if Rank_Of (S) = Start_Rank and then Empty_At (X + Fwd) then
                        Add (S, Square (X + Fwd), Double_Push);
                     end if;
                  end if;
                  for Side_Step in -1 .. 1 loop
                     if Side_Step /= 0 then
                        X := Integer (S) + Fwd + Side_Step;
                        if Valid (X) then
                           if not Empty_At (X)
                             and then Color_Of (P.Cells (Square (X))) = Them
                           then
                              Add_Pawn (S, Square (X), Capture);
                           elsif P.Has_EP and then Square (X) = P.EP then
                              Add (S, Square (X), En_Passant);
                           end if;
                        end if;
                     end if;
                  end loop;
               when Knight => Steps (S, Knight_Steps, False);
               when Bishop => Steps (S, Bishop_Dirs, True);
               when Rook   => Steps (S, Rook_Dirs, True);
               when Queen  =>
                  Steps (S, Bishop_Dirs, True);
                  Steps (S, Rook_Dirs, True);
               when King   =>
                  Steps (S, King_Steps, False);
                  Castles (S);
            end case;
         end if;
      end loop;
   end Generate_Pseudo;

   ---------------
   -- Make_Move --
   ---------------

   procedure Make_Move (P : in out Position; M : Move; U : out Undo_Info) is
      use Chess.Zobrist;
      Us     : constant Color := P.Side;
      Moving : constant Real_Piece := P.Cells (M.From);
      Placed : constant Real_Piece := (if M.Promo /= Empty then M.Promo else Moving);
      K      : Interfaces.Unsigned_64 := P.Key xor Side_Key xor Castle_Key (Mask_Of (P.Castling));
      Cap_Sq : Square := M.To;

      procedure Lift (S : Square) is
      begin
         if P.Cells (S) /= Empty then
            K := K xor Piece_Key (P.Cells (S), S);
            P.Cells (S) := Empty;
         end if;
      end Lift;

      procedure Put (S : Square; Q : Real_Piece) is
      begin
         K := K xor Piece_Key (Q, S);
         P.Cells (S) := Q;
      end Put;

      procedure Clear_Rights (S : Square) is
      begin
         case S is
            when 0   => P.Castling.White_Queen_Side := False;
            when 7   => P.Castling.White_King_Side := False;
            when 4   => P.Castling.White_Queen_Side := False;
                        P.Castling.White_King_Side := False;
            when 112 => P.Castling.Black_Queen_Side := False;
            when 119 => P.Castling.Black_King_Side := False;
            when 116 => P.Castling.Black_Queen_Side := False;
                        P.Castling.Black_King_Side := False;
            when others => null;
         end case;
      end Clear_Rights;
   begin
      U := (Captured => Empty, Castling => P.Castling, Has_EP => P.Has_EP,
            EP => P.EP, Halfmove => P.Halfmove, Fullmove => P.Fullmove,
            Key => P.Key);
      if P.Has_EP then
         K := K xor EP_Key (File_Of (P.EP));
      end if;
      if M.Kind = En_Passant then
         Cap_Sq := (if Us = White then M.To - 16 else M.To + 16);
      end if;
      U.Captured := P.Cells (Cap_Sq);
      Lift (Cap_Sq);
      Lift (M.From);
      Put (M.To, Placed);
      if M.Kind = Castle_King then
         Lift (M.From + 3);
         Put (M.From + 1, Make_Piece (Us, Rook));
      elsif M.Kind = Castle_Queen then
         Lift (M.From - 4);
         Put (M.From - 1, Make_Piece (Us, Rook));
      end if;
      if Kind_Of (Moving) = King then
         P.Kings (Us) := M.To;
      end if;
      Clear_Rights (M.From);
      Clear_Rights (M.To);
      --  En-passant target only when an enemy pawn stands beside the
      --  pushed pawn, so repetition keys match FIDE (pins are ignored).
      P.Has_EP := False;
      if M.Kind = Double_Push then
         declare
            Enemy_Pawn : constant Piece := Make_Piece (Opponent (Us), Pawn);
            L : constant Integer := Integer (M.To) - 1;
            R : constant Integer := Integer (M.To) + 1;
         begin
            if (Valid (L) and then P.Cells (Square (L)) = Enemy_Pawn)
              or else (Valid (R) and then P.Cells (Square (R)) = Enemy_Pawn)
            then
               P.Has_EP := True;
               P.EP := Square ((Integer (M.From) + Integer (M.To)) / 2);
               K := K xor EP_Key (File_Of (P.EP));
            end if;
         end;
      end if;
      if Kind_Of (Moving) = Pawn or else U.Captured /= Empty then
         P.Halfmove := 0;
      elsif P.Halfmove < Halfmove_Count'Last then
         P.Halfmove := P.Halfmove + 1;
      end if;
      if Us = Black and then P.Fullmove < Fullmove_Count'Last then
         P.Fullmove := P.Fullmove + 1;
      end if;
      P.Side := Opponent (Us);
      P.Key := K xor Castle_Key (Mask_Of (P.Castling));
   end Make_Move;

   -----------------
   -- Unmake_Move --
   -----------------

   procedure Unmake_Move (P : in out Position; M : Move; U : Undo_Info) is
      Us     : constant Color := Opponent (P.Side);
      Placed : constant Real_Piece := P.Cells (M.To);
      Moving : constant Real_Piece :=
        (if M.Promo /= Empty then Make_Piece (Us, Pawn) else Placed);
   begin
      P.Side := Us;
      P.Cells (M.To) := Empty;
      P.Cells (M.From) := Moving;
      if M.Kind = En_Passant then
         P.Cells ((if Us = White then M.To - 16 else M.To + 16)) := U.Captured;
      else
         P.Cells (M.To) := U.Captured;
      end if;
      if M.Kind = Castle_King then
         P.Cells (M.From + 1) := Empty;
         P.Cells (M.From + 3) := Make_Piece (Us, Rook);
      elsif M.Kind = Castle_Queen then
         P.Cells (M.From - 1) := Empty;
         P.Cells (M.From - 4) := Make_Piece (Us, Rook);
      end if;
      if Kind_Of (Moving) = King then
         P.Kings (Us) := M.From;
      end if;
      P.Castling := U.Castling;
      P.Has_EP := U.Has_EP;
      P.EP := U.EP;
      P.Halfmove := U.Halfmove;
      P.Fullmove := U.Fullmove;
      P.Key := U.Key;
   end Unmake_Move;

   --------------------
   -- Generate_Legal --
   --------------------

   procedure Generate_Legal (P : in out Position; L : out Move_List) is
      Pseudo : Move_List;
      U      : Undo_Info;
      Us     : constant Color := P.Side;
   begin
      Generate_Pseudo (P, Pseudo);
      L.Count := 0;
      for I in 1 .. Pseudo.Count loop
         Make_Move (P, Pseudo.Items (I), U);
         if not In_Check (P, Us) then
            L.Count := L.Count + 1;
            L.Items (L.Count) := Pseudo.Items (I);
         end if;
         Unmake_Move (P, Pseudo.Items (I), U);
      end loop;
   end Generate_Legal;

   -----------
   -- Perft --
   -----------

   procedure Perft
     (P : in out Position; Depth : Natural; Nodes : out Interfaces.Unsigned_64;
      Check_Keys : Boolean := False)
   is
      L   : Move_List;
      U   : Undo_Info;
      Sub : Interfaces.Unsigned_64;
   begin
      pragma Assert (not Check_Keys or else P.Key = Full_Key (P),
                     "incremental Zobrist key differs from Full_Key");
      if Depth = 0 then
         Nodes := 1;
         return;
      end if;
      Generate_Legal (P, L);
      if Depth = 1 and then not Check_Keys then
         Nodes := Interfaces.Unsigned_64 (L.Count);
         return;
      end if;
      Nodes := 0;
      for I in 1 .. L.Count loop
         Make_Move (P, L.Items (I), U);
         Perft (P, Depth - 1, Sub, Check_Keys);
         Unmake_Move (P, L.Items (I), U);
         Nodes := Nodes + Sub;
      end loop;
   end Perft;

   ----------
   -- Find --
   ----------

   function Find (L : Move_List; From, To : Square; Promo : Piece) return Move_Count is
   begin
      for I in 1 .. L.Count loop
         if L.Items (I).From = From and then L.Items (I).To = To
           and then L.Items (I).Promo = Promo
         then
            return I;
         end if;
      end loop;
      return 0;
   end Find;

end Chess.Movegen;
