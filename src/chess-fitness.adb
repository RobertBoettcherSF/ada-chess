with Chess.Random;
with Chess.Zobrist;
with Chess.Rules;

package body Chess.Fitness is

   type Attack_Info is record
      Count    : Natural;
      Min_Value : Natural;     --  value of the cheapest attacker (King = 2000)
   end record;
   type Attack_Map is array (Square) of Attack_Info;

   type Offsets is array (Positive range <>) of Integer;
   Knight_Steps : constant Offsets := [33, 31, 18, 14, -33, -31, -18, -14];
   King_Steps   : constant Offsets := [1, 15, 16, 17, -1, -15, -16, -17];
   Bishop_Dirs  : constant Offsets := [15, 17, -15, -17];
   Rook_Dirs    : constant Offsets := [1, 16, -1, -16];

   function Valid (X : Integer) return Boolean is
     (X in 0 .. 127 and then Is_On_Board (Square (X)));

   procedure Attacks (P : Position; C : Color; A : out Attack_Map) is
      procedure Mark (X : Integer; V : Natural) is
      begin
         if Valid (X) then
            A (Square (X)).Count := A (Square (X)).Count + 1;
            A (Square (X)).Min_Value := Natural'Min (A (Square (X)).Min_Value, V);
         end if;
      end Mark;

      procedure Slide (S : Square; Dirs : Offsets; V : Natural) is
         X : Integer;
      begin
         for D of Dirs loop
            X := Integer (S) + D;
            while Valid (X) loop
               Mark (X, V);
               exit when P.Cells (Square (X)) /= Empty;
               X := X + D;
            end loop;
         end loop;
      end Slide;

      Fwd : constant Integer := (if C = White then 16 else -16);
   begin
      A := [others => (Count => 0, Min_Value => Natural'Last)];
      for S in Square loop
         if Is_On_Board (S) and then P.Cells (S) /= Empty
           and then Color_Of (P.Cells (S)) = C
         then
            declare
               K : constant Piece_Kind := Kind_Of (P.Cells (S));
               V : constant Natural := (if K = King then 2_000 else Piece_Value (K));
            begin
               case K is
                  when Pawn =>
                     Mark (Integer (S) + Fwd - 1, V);
                     Mark (Integer (S) + Fwd + 1, V);
                  when Knight =>
                     for D of Knight_Steps loop
                        Mark (Integer (S) + D, V);
                     end loop;
                  when Bishop => Slide (S, Bishop_Dirs, V);
                  when Rook   => Slide (S, Rook_Dirs, V);
                  when Queen  =>
                     Slide (S, Bishop_Dirs, V);
                     Slide (S, Rook_Dirs, V);
                  when King   =>
                     for D of King_Steps loop
                        Mark (Integer (S) + D, V);
                     end loop;
               end case;
            end;
         end if;
      end loop;
   end Attacks;

   procedure Jitter
     (W : in out Weight_Array; Rng : in out Unsigned_64; Percent : Natural)
   is
      Pick : Positive;
   begin
      for T in Term loop
         Chess.Random.Pick (Rng, 2 * Percent + 1, Pick);
         if T /= Mate then   --  mate stays decisive and inside the range
            W (T) := W (T) + W (T) * (Pick - 1 - Percent) / 100;
         end if;
      end loop;
   end Jitter;

   function Hash (W : Weight_Array) return Unsigned_64 is
      H : Unsigned_64 := 0;
   begin
      for T in Term loop
         H := Chess.Zobrist.Mix (H xor Unsigned_64'Mod (W (T)));
      end loop;
      return H;
   end Hash;

   procedure Evaluate
     (P : Position; Ctx : Move_Context; W : Weight_Array;
      Values : out Term_Values; Score : out Integer)
   is
      Us   : constant Color := Ctx.Us;
      Them : constant Color := Opponent (Us);
      F    : Term_Values := [others => 0];
      Ours, Theirs : Attack_Map;
      Mat  : Integer := 0;
      NP   : array (Color) of Natural := [others => 0];    --  non-pawn material
      Home_Minors : array (Color) of Natural := [others => 0];
      Queens : array (Color) of Natural := [others => 0];

      --  No enemy pawn ahead of a C pawn on Sq, on its file or the two next.
      function Is_Passed (Sq : Square; C : Color) return Boolean is
         F    : constant File_Index := File_Of (Sq);
         Them_P : constant Piece := Make_Piece (Opponent (C), Pawn);
      begin
         for R in Rank_Index loop
            if (C = White and then R > Rank_Of (Sq)) or else (C = Black and then R < Rank_Of (Sq)) then
               for DF in -1 .. 1 loop
                  if F + DF in File_Index and then P.Cells (Make_Square (F + DF, R)) = Them_P then
                     return False;
                  end if;
               end loop;
            end if;
         end loop;
         return True;
      end Is_Passed;
   begin
      Attacks (P, Us, Ours);
      Attacks (P, Them, Theirs);
      for S in Square loop
         if Is_On_Board (S) and then P.Cells (S) /= Empty then
            declare
               C : constant Color := Color_Of (P.Cells (S));
               K : constant Piece_Kind := Kind_Of (P.Cells (S));
               Sign : constant Integer := (if C = Us then 1 else -1);
               Adv : constant Integer :=
                 (if C = White then Rank_Of (S) - 1 else 6 - Rank_Of (S));
            begin
               Mat := Mat + Sign * Piece_Value (K);
               if K not in Pawn | King then
                  NP (C) := NP (C) + Piece_Value (K);
               end if;
               if K = Pawn then
                  F (Pawn_Advance) := F (Pawn_Advance) + Sign * Adv;
                  --  v0.10: advanced passed pawns (relative 6th = Adv 4, 7th = Adv 5),
                  --  more if the enemy king is outside the pawn's square.
                  if Adv >= 4 and then Is_Passed (S, C) then
                     declare
                        Q_Sq  : constant Square := Make_Square (File_Of (S), (if C = White then 7 else 0));
                        KO    : constant Square := P.Kings (Opponent (C));
                        Steps : constant Natural := 6 - Adv;         --  pushes to promote
                        Dist  : constant Natural :=
                          Natural'Max (abs (File_Of (KO) - File_Of (Q_Sq)), abs (Rank_Of (KO) - Rank_Of (Q_Sq)));
                        Tempo : constant Natural := (if P.Side = C then 1 else 0);
                        Units : Natural := (if Adv = 5 then 2 else 1);
                     begin
                        if Dist > Steps + 1 - Tempo then   --  rule of the square (defender to move steps in)
                           Units := Units + 2;
                        end if;
                        F (Passed_Pawn) := F (Passed_Pawn) + Sign * Units;
                     end;
                  end if;
               end if;
               if K = Queen then
                  Queens (C) := Queens (C) + 1;
               end if;
               --  Opening terms count for both sides (ours minus theirs), so
               --  the score means the same at every search depth.
               if K = Pawn and then Ctx.Own_Move_No <= 4
                 and then File_Of (S) in 3 | 4 and then Adv > 0
               then
                  F (Centre_Pawns) := F (Centre_Pawns) + Sign;
               end if;
               if K = Knight and then Ctx.Own_Move_No <= 4
                 and then Rank_Of (S) /= (if C = White then 0 else 7)
               then
                  F (Knight_Develop) := F (Knight_Develop) + Sign * (if File_Of (S) in 2 | 5 then 2 else 1);
               end if;
               if K in Knight | Bishop and then Rank_Of (S) = (if C = White then 0 else 7)
                 and then File_Of (S) in 1 | 2 | 5 | 6
               then
                  F (Hinder_Develop) := F (Hinder_Develop) - Sign;   --  theirs at home minus ours
                  Home_Minors (C) := Home_Minors (C) + 1;
               end if;
               --  Our piece en prise (pawns are exempt: the pawn-honour rule).
               if C = Us and then K not in Pawn | King and then Theirs (S).Count > 0 then
                  declare
                     Loss : constant Integer :=
                       (if Ours (S).Count = 0 then Piece_Value (K)
                        elsif Theirs (S).Min_Value < Piece_Value (K)
                        then Piece_Value (K) - Theirs (S).Min_Value
                        else 0);
                  begin
                     F (Hanging) := Integer'Min (F (Hanging), -Loss);
                  end;
               end if;
            end;
         end if;
      end loop;
      F (Material) := Mat;
      F (Pawn_Capture) := (if Ctx.Moved_Kind = Pawn and then Ctx.Was_Capture then 1 else 0);
      declare
         KS : constant Square := P.Kings (Them);
         OS : constant Square := P.Kings (Us);
      begin
         for D in -17 .. 17 loop
            if D in -17 .. -15 | -1 .. 1 | 15 .. 17 then
               if Valid (Integer (KS) + D) then
                  F (King_Pressure) := F (King_Pressure) + Ours (Square (Integer (KS) + D)).Count;
               end if;
               if Valid (Integer (OS) + D) then
                  F (King_Pressure) := F (King_Pressure) - Theirs (Square (Integer (OS) + D)).Count;
               end if;
            end if;
         end loop;
      end;
      --  v0.9 Mop_Up: a side far ahead against few pieces drives the
      --  enemy king to the edge (3 per step from the centre) and brings
      --  its own king near (14 minus the king distance); ours minus theirs.
      declare
         function Centre_Dist (Sq : Square) return Natural is
           (Natural'Max (3 - File_Of (Sq), File_Of (Sq) - 4)
            + Natural'Max (3 - Rank_Of (Sq), Rank_Of (Sq) - 4));
         function Mop (C : Color) return Integer is
            O    : constant Color := Opponent (C);
            Lead : constant Integer := (if C = Us then Mat else -Mat);
            KC   : constant Square := P.Kings (C);
            KO   : constant Square := P.Kings (O);
         begin
            if Lead >= Mop_Lead and then NP (O) <= Mop_Their_Max and then NP (C) >= Mop_Own_Min then
               return 3 * Centre_Dist (KO)
                 + 14 - (abs (File_Of (KC) - File_Of (KO)) + abs (Rank_Of (KC) - Rank_Of (KO)));
            end if;
            return 0;
         end Mop;
      begin
         F (Mop_Up) := Mop (Us) - Mop (Them);
      end;
      --  v0.9 Develop_Order: pawns and minors first. One unit each for a
      --  queen or rook off its home square in the first Develop_Moves own
      --  moves while a minor is still at home (a castled rook is home), and
      --  for a king off e1/castled squares (a1, b1, c1, g1, h1) while the
      --  opponent has King_Walk_Material in pieces; theirs minus ours.
      declare
         function Violations (C : Color) return Natural is
            Back : constant Rank_Index := (if C = White then 0 else 7);
            KS   : constant Square := P.Kings (C);
            N    : Natural := 0;
            Castled_K : constant Boolean := Rank_Of (KS) = Back and then File_Of (KS) >= 6;
            Castled_Q : constant Boolean := Rank_Of (KS) = Back and then File_Of (KS) <= 2;
         begin
            if Ctx.Own_Move_No <= Develop_Moves and then Home_Minors (C) > 0 then
               for Sq in Square loop
                  if Is_On_Board (Sq) and then P.Cells (Sq) /= Empty
                    and then Color_Of (P.Cells (Sq)) = C
                  then
                     case Kind_Of (P.Cells (Sq)) is
                        when Queen =>
                           if Sq /= Make_Square (3, Back) then
                              N := N + 1;
                           end if;
                        when Rook =>
                           if not (Rank_Of (Sq) = Back
                                   and then (File_Of (Sq) in 0 | 7
                                             or else (File_Of (Sq) = 5 and then Castled_K)
                                             or else (File_Of (Sq) = 3 and then Castled_Q)))
                           then
                              N := N + 1;
                           end if;
                        when others => null;
                     end case;
                  end if;
               end loop;
            end if;
            if NP (Opponent (C)) >= King_Walk_Material
              and then not (Rank_Of (KS) = Back and then File_Of (KS) in 0 | 1 | 2 | 4 | 6 | 7)
            then
               N := N + 1;
            end if;
            return N;
         end Violations;
      begin
         F (Develop_Order) := Violations (Them) - Violations (Us);
      end;
      --  v0.10 Progress: the side a pawn or more ahead loses a little as
      --  the fifty-move clock runs (pawn moves and captures reset it).
      if Mat >= Progress_Lead then
         F (Progress) := -Natural'Min (P.Halfmove, 100);
      elsif Mat <= -Progress_Lead then
         F (Progress) := Natural'Min (P.Halfmove, 100);
      end if;
      --  v0.10 King_Centre: one unit for a king on the d/e/f file after own
      --  move Centre_Moves while the opponent has a queen, and one per own
      --  f/g/h pawn off its 2nd rank while the king is still on e1/e8.
      declare
         function Exposure (C : Color) return Natural is
            KS   : constant Square := P.Kings (C);
            Back : constant Rank_Index := (if C = White then 0 else 7);
            Home : constant Rank_Index := (if C = White then 1 else 6);
            N    : Natural := 0;
         begin
            if Ctx.Own_Move_No > Centre_Moves and then Queens (Opponent (C)) > 0
              and then File_Of (KS) in 3 .. 5
            then
               N := N + 1;
            end if;
            if KS = Make_Square (4, Back) then
               for F_I in 5 .. 7 loop
                  for R in Rank_Index loop
                     if R /= Home and then P.Cells (Make_Square (F_I, R)) = Make_Piece (C, Pawn) then
                        N := N + 1;
                     end if;
                  end loop;
               end loop;
            end if;
            return N;
         end Exposure;
      begin
         F (King_Centre) := Exposure (Them) - Exposure (Us);
      end;
      F (King_Confinement) := 8 - Natural'Min (Ctx.King_Replies, 8);
      F (Check) := (if Ctx.Gives_Check then 1 else 0);
      F (Hinder_Mobility) := -Ctx.Replies;
      F (Promotion) := (if Ctx.Was_Promotion then 1 else 0);
      F (Mate) := (if Ctx.Replies = 0 and then Ctx.Gives_Check then 1 else 0);
      if (Ctx.Replies = 0 and then not Ctx.Gives_Check)      --  stalemate
        or else (Ctx.Replies > 0
                 and then (Ctx.Repetitions >= 3
                           or else P.Halfmove >= 100
                           or else Chess.Rules.Insufficient_Material (P)))
      then
         --  v0.9: a draw is only a draw: no material or other terms, and
         --  the sign is symmetric (bad for the side a pawn or more ahead,
         --  good for the side behind, 0 when level).
         Values := [others => 0];
         Values (Draw) := (if Mat >= 100 then -W (Draw) / 100
                           elsif Mat <= -100 then W (Draw) / 100 else 0);
         Score := Values (Draw);
         return;
      end if;
      Score := 0;
      for T in Term loop
         Values (T) := W (T) * F (T) / 100;
         Score := Score + Values (T);
      end loop;
   end Evaluate;

end Chess.Fitness;
