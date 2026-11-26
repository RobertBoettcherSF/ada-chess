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
               if K = Pawn then
                  F (Pawn_Advance) := F (Pawn_Advance) + Sign * Adv;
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
      F (King_Confinement) := 8 - Natural'Min (Ctx.King_Replies, 8);
      F (Check) := (if Ctx.Gives_Check then 1 else 0);
      F (Hinder_Mobility) := -Ctx.Replies;
      F (Promotion) := (if Ctx.Was_Promotion then 1 else 0);
      F (Mate) := (if Ctx.Replies = 0 and then Ctx.Gives_Check then 1 else 0);
      if (Ctx.Replies = 0 and then not Ctx.Gives_Check)      --  stalemate
        or else Ctx.Repetitions >= 3
        or else P.Halfmove >= 100
        or else Chess.Rules.Insufficient_Material (P)
      then
         F (Draw) := (if Mat >= 0 then -1 else 1);
      end if;
      Score := 0;
      for T in Term loop
         Values (T) := W (T) * F (T) / 100;
         Score := Score + Values (T);
      end loop;
   end Evaluate;

end Chess.Fitness;
