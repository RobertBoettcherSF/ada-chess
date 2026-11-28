with Chess.Random;
with Chess.Zobrist;
with Chess.Rules;
with Chess.Material; use Chess.Material;

package body Chess.Fitness is

   type Attack_Info is record
      Count    : Natural;
      Min_Value : Natural;     --  value of the cheapest attacker (King = 2000)
   end record;
   type Attack_Map is array (Square) of Attack_Info;

   type Square_List is array (1 .. 64) of Square;

   type Offsets is array (Positive range <>) of Integer;
   Knight_Steps : constant Offsets := [33, 31, 18, 14, -33, -31, -18, -14];
   King_Steps   : constant Offsets := [1, 15, 16, 17, -1, -15, -16, -17];
   Bishop_Dirs  : constant Offsets := [15, 17, -15, -17];
   Rook_Dirs    : constant Offsets := [1, 16, -1, -16];

   function Valid (X : Integer) return Boolean is
     (X in 0 .. 127 and then Is_On_Board (Square (X)));

   --  Squares attacked by C's pieces among Occupied (1 .. N): how often,
   --  and by the cheapest attacker.
   procedure Attacks
     (P : Position; C : Color; Occupied : Square_List; N : Natural; A : out Attack_Map)
   is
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
      for I in 1 .. N loop
         if Color_Of (P.Cells (Occupied (I))) = C then
            declare
               S : constant Square := Occupied (I);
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

   ----------------------------------------------------------------------
   --  Facts shared by the terms: one board scan for material, one attack
   --  map per side, and the occupied squares in board order.
   ----------------------------------------------------------------------

   type Facts is record
      Us, Them : Color;
      Mat      : Integer;          --  Us's material lead
      Sum      : Summary;
      Ours, Theirs : Attack_Map;
      Occupied : Square_List;
      N_Occ    : Natural range 0 .. 64;
      Home_Minors : Color_Counts;  --  knights and bishops still on b/c/f/g of the back rank
   end record;

   function Back_Rank (C : Color) return Rank_Index is (if C = White then 0 else 7);

   --  Pawn ranks advanced from its start (0 .. 5).
   function Advance (C : Color; Sq : Square) return Integer is
     (if C = White then Rank_Of (Sq) - 1 else 6 - Rank_Of (Sq));

   function Sign (X : Facts; C : Color) return Integer is (if C = X.Us then 1 else -1);

   function Is_Home_Minor (C : Color; K : Piece_Kind; Sq : Square) return Boolean is
     (K in Knight | Bishop and then Rank_Of (Sq) = Back_Rank (C)
      and then File_Of (Sq) in 1 | 2 | 5 | 6);

   procedure Gather (P : Position; Us : Color; X : out Facts) is
   begin
      X.Us := Us;
      X.Them := Opponent (Us);
      X.Sum := Empty_Summary;
      X.Home_Minors := [others => 0];
      X.N_Occ := 0;
      for S in Square loop
         if Is_On_Board (S) and then P.Cells (S) /= Empty then
            declare
               C : constant Color := Color_Of (P.Cells (S));
               K : constant Piece_Kind := Kind_Of (P.Cells (S));
            begin
               X.N_Occ := X.N_Occ + 1;
               X.Occupied (X.N_Occ) := S;
               Add (X.Sum, C, K);
               if Is_Home_Minor (C, K, S) then
                  X.Home_Minors (C) := X.Home_Minors (C) + 1;
               end if;
            end;
         end if;
      end loop;
      X.Mat := Lead (X.Sum, Us);
      Attacks (P, X.Us, X.Occupied, X.N_Occ, X.Ours);
      Attacks (P, X.Them, X.Occupied, X.N_Occ, X.Theirs);
   end Gather;

   ----------------------------------------------------------------------
   --  One small function per term (feature units, before the weight).
   ----------------------------------------------------------------------

   function Pawn_Advance_F (P : Position; X : Facts) return Integer is
      F : Integer := 0;
   begin
      for I in 1 .. X.N_Occ loop
         declare
            S : constant Square := X.Occupied (I);
            C : constant Color := Color_Of (P.Cells (S));
         begin
            if Kind_Of (P.Cells (S)) = Pawn then
               F := F + Sign (X, C) * Advance (C, S);
            end if;
         end;
      end loop;
      return F;
   end Pawn_Advance_F;

   --  Opening terms count for both sides (ours minus theirs), so the score
   --  means the same at every search depth.
   function Centre_Pawns_F (P : Position; Ctx : Move_Context; X : Facts) return Integer is
      F : Integer := 0;
   begin
      if Ctx.Own_Move_No <= 4 then
         for I in 1 .. X.N_Occ loop
            declare
               S : constant Square := X.Occupied (I);
               C : constant Color := Color_Of (P.Cells (S));
            begin
               if Kind_Of (P.Cells (S)) = Pawn and then File_Of (S) in 3 | 4 and then Advance (C, S) > 0 then
                  F := F + Sign (X, C);
               end if;
            end;
         end loop;
      end if;
      return F;
   end Centre_Pawns_F;

   function Knight_Develop_F (P : Position; Ctx : Move_Context; X : Facts) return Integer is
      F : Integer := 0;
   begin
      if Ctx.Own_Move_No <= 4 then
         for I in 1 .. X.N_Occ loop
            declare
               S : constant Square := X.Occupied (I);
               C : constant Color := Color_Of (P.Cells (S));
            begin
               if Kind_Of (P.Cells (S)) = Knight and then Rank_Of (S) /= Back_Rank (C) then
                  F := F + Sign (X, C) * (if File_Of (S) in 2 | 5 then 2 else 1);
               end if;
            end;
         end loop;
      end if;
      return F;
   end Knight_Develop_F;

   function King_Pressure_F (P : Position; X : Facts) return Integer is
      KS : constant Square := P.Kings (X.Them);
      OS : constant Square := P.Kings (X.Us);
      F  : Integer := 0;
   begin
      for D in -17 .. 17 loop
         if D in -17 .. -15 | -1 .. 1 | 15 .. 17 then
            if Valid (Integer (KS) + D) then
               F := F + X.Ours (Square (Integer (KS) + D)).Count;
            end if;
            if Valid (Integer (OS) + D) then
               F := F - X.Theirs (Square (Integer (OS) + D)).Count;
            end if;
         end if;
      end loop;
      return F;
   end King_Pressure_F;

   --  Opponent minors still at home minus ours.
   function Hinder_Develop_F (X : Facts) return Integer is
     (X.Home_Minors (X.Them) - X.Home_Minors (X.Us));

   --  Minus our worst loss to one capture (pawns exempt: the pawn-honour rule).
   function Hanging_F (P : Position; X : Facts) return Integer is
      F : Integer := 0;
   begin
      for I in 1 .. X.N_Occ loop
         declare
            S : constant Square := X.Occupied (I);
            K : constant Piece_Kind := Kind_Of (P.Cells (S));
         begin
            if Color_Of (P.Cells (S)) = X.Us and then K not in Pawn | King
              and then X.Theirs (S).Count > 0
            then
               declare
                  Loss : constant Integer :=
                    (if X.Ours (S).Count = 0 then Piece_Value (K)
                     elsif X.Theirs (S).Min_Value < Piece_Value (K)
                     then Piece_Value (K) - X.Theirs (S).Min_Value
                     else 0);
               begin
                  F := Integer'Min (F, -Loss);
               end;
            end if;
         end;
      end loop;
      return F;
   end Hanging_F;

   --  v0.9 Mop_Up: a side far ahead against few pieces drives the enemy
   --  king to the edge (3 per step from the centre) and brings its own
   --  king near (14 minus the king distance); ours minus theirs.
   function Mop_Up_F (P : Position; X : Facts) return Integer is
      function Centre_Dist (Sq : Square) return Natural is
        (Natural'Max (3 - File_Of (Sq), File_Of (Sq) - 4)
         + Natural'Max (3 - Rank_Of (Sq), Rank_Of (Sq) - 4));
      function Mop (C : Color) return Integer is
         O  : constant Color := Opponent (C);
         KC : constant Square := P.Kings (C);
         KO : constant Square := P.Kings (O);
      begin
         if Lead (X.Sum, C) >= Mop_Lead and then X.Sum.Non_Pawn (O) <= Mop_Their_Max
           and then X.Sum.Non_Pawn (C) >= Mop_Own_Min
         then
            return 3 * Centre_Dist (KO)
              + 14 - (abs (File_Of (KC) - File_Of (KO)) + abs (Rank_Of (KC) - Rank_Of (KO)));
         end if;
         return 0;
      end Mop;
   begin
      return Mop (X.Us) - Mop (X.Them);
   end Mop_Up_F;

   --  v0.9 Develop_Order: pawns and minors first. One unit each for a queen
   --  or rook off its home square in the first Develop_Moves own moves
   --  while a minor is still at home (a castled rook is home), and for a
   --  king off e1/castled squares (a1, b1, c1, g1, h1) while the opponent
   --  has King_Walk_Material in pieces; theirs minus ours.
   function Develop_Order_F (P : Position; Ctx : Move_Context; X : Facts) return Integer is
      function Violations (C : Color) return Natural is
         Back : constant Rank_Index := Back_Rank (C);
         KS   : constant Square := P.Kings (C);
         Castled_K : constant Boolean := Rank_Of (KS) = Back and then File_Of (KS) >= 6;
         Castled_Q : constant Boolean := Rank_Of (KS) = Back and then File_Of (KS) <= 2;
         N    : Natural := 0;
      begin
         if Ctx.Own_Move_No <= Develop_Moves and then X.Home_Minors (C) > 0 then
            for I in 1 .. X.N_Occ loop
               declare
                  Sq : constant Square := X.Occupied (I);
               begin
                  if Color_Of (P.Cells (Sq)) = C then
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
               end;
            end loop;
         end if;
         if X.Sum.Non_Pawn (Opponent (C)) >= King_Walk_Material
           and then not (Rank_Of (KS) = Back and then File_Of (KS) in 0 | 1 | 2 | 4 | 6 | 7)
         then
            N := N + 1;
         end if;
         return N;
      end Violations;
   begin
      return Violations (X.Them) - Violations (X.Us);
   end Develop_Order_F;

   --  v0.10 Progress: the side ahead loses a little as the fifty-move
   --  clock runs (pawn moves and captures reset it).
   function Progress_F (P : Position; X : Facts) return Integer is
     (if Is_Ahead (X.Sum, X.Us) then -Natural'Min (P.Halfmove, 100)
      elsif Is_Ahead (X.Sum, X.Them) then Natural'Min (P.Halfmove, 100)
      else 0);

   --  v0.10 advanced passed pawns (relative 6th = Advance 4, 7th = 5), more
   --  if the enemy king is outside the pawn's square.
   function Passed_Pawn_F (P : Position; X : Facts) return Integer is
      F : Integer := 0;
   begin
      for I in 1 .. X.N_Occ loop
         declare
            S   : constant Square := X.Occupied (I);
            C   : constant Color := Color_Of (P.Cells (S));
            Adv : constant Integer := Advance (C, S);
         begin
            if Kind_Of (P.Cells (S)) = Pawn and then Adv >= 4 and then Is_Passed (P, S, C) then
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
                  F := F + Sign (X, C) * Units;
               end;
            end if;
         end;
      end loop;
      return F;
   end Passed_Pawn_F;

   --  v0.10 King_Centre: one unit for a king on the d/e/f file after own
   --  move Centre_Moves while the opponent has a queen, and one per own
   --  f/g/h pawn off its 2nd rank while the king is still on e1/e8;
   --  theirs minus ours.
   function King_Centre_F (P : Position; Ctx : Move_Context; X : Facts) return Integer is
      function Exposure (C : Color) return Natural is
         KS   : constant Square := P.Kings (C);
         Home : constant Rank_Index := (if C = White then 1 else 6);
         N    : Natural := 0;
      begin
         if Ctx.Own_Move_No > Centre_Moves and then X.Sum.Queens (Opponent (C)) > 0
           and then File_Of (KS) in 3 .. 5
         then
            N := N + 1;
         end if;
         if KS = Make_Square (4, Back_Rank (C)) then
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
      return Exposure (X.Them) - Exposure (X.Us);
   end King_Centre_F;

   ----------------------------------------------------------------------
   --  The term table: Feature (T) for every term, in term (ABI) order.
   ----------------------------------------------------------------------

   function Feature
     (T : Term; P : Position; Ctx : Move_Context; X : Facts) return Integer is
     (case T is
         when Material         => X.Mat,
         when Pawn_Advance     => Pawn_Advance_F (P, X),
         when Pawn_Capture     => (if Ctx.Moved_Kind = Pawn and then Ctx.Was_Capture then 1 else 0),
         when Centre_Pawns     => Centre_Pawns_F (P, Ctx, X),
         when Knight_Develop   => Knight_Develop_F (P, Ctx, X),
         when King_Pressure    => King_Pressure_F (P, X),
         when King_Confinement => 8 - Natural'Min (Ctx.King_Replies, 8),
         when Check            => (if Ctx.Gives_Check then 1 else 0),
         when Hinder_Mobility  => -Ctx.Replies,
         when Hinder_Develop   => Hinder_Develop_F (X),
         when Hanging          => Hanging_F (P, X),
         when Promotion        => (if Ctx.Was_Promotion then 1 else 0),
         when Mate             => (if Ctx.Replies = 0 and then Ctx.Gives_Check then 1 else 0),
         when Draw             => 0,      --  only scored on a drawn position (below)
         when Mop_Up           => Mop_Up_F (P, X),
         when Develop_Order    => Develop_Order_F (P, Ctx, X),
         when Progress         => Progress_F (P, X),
         when Passed_Pawn      => Passed_Pawn_F (P, X),
         when King_Centre      => King_Centre_F (P, Ctx, X));

   function Is_Draw (P : Position; Ctx : Move_Context) return Boolean is
     ((Ctx.Replies = 0 and then not Ctx.Gives_Check)                 --  stalemate
      or else (Ctx.Replies > 0
               and then (Ctx.Repetitions >= 3
                         or else P.Halfmove >= 100
                         or else Chess.Rules.Insufficient_Material (P))));

   --------------
   -- Evaluate --
   --------------

   procedure Evaluate
     (P : Position; Ctx : Move_Context; W : Weight_Array;
      Values : out Term_Values; Score : out Integer)
   is
      X : Facts;
   begin
      if Is_Draw (P, Ctx) then
         --  v0.9: a draw is only a draw: no material or other terms, and
         --  the sign is symmetric (bad for the side ahead, good for the
         --  side behind, 0 when level).
         declare
            S : constant Summary := Summarise (P);
         begin
            Values := [others => 0];
            Values (Draw) := (if Is_Ahead (S, Ctx.Us) then -W (Draw) / 100
                              elsif Is_Ahead (S, Opponent (Ctx.Us)) then W (Draw) / 100 else 0);
            Score := Values (Draw);
         end;
         return;
      end if;
      Gather (P, Ctx.Us, X);
      Score := 0;
      for T in Term loop
         Values (T) := W (T) * Feature (T, P, Ctx, X) / 100;
         Score := Score + Values (T);
      end loop;
   end Evaluate;

end Chess.Fitness;
