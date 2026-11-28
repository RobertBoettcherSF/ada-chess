--  v0.11: the one material / phase helper. Piece values, each side's
--  material and non-pawn material, queens on the board, who is ahead and
--  whether the position counts as an endgame. Used by the fitness terms
--  (Material, Draw, Mop_Up, Progress, King_Centre), the search (draw
--  scoring for the side ahead, endgame extensions) and the game rules
--  (endgame think time, Auto draw claims), so they all agree.
with Chess.Types; use Chess.Types;
with Chess.Board; use Chess.Board;

package Chess.Material is

   function Piece_Value (K : Piece_Kind) return Natural is
     (case K is
         when Pawn => 100, when Knight => 320, when Bishop => 330,
         when Rook => 500, when Queen => 900, when King => 0);

   --  A side this many centipawns of material ahead counts as ahead:
   --  draws score against it (search, Draw term), the Progress term runs
   --  for it, and an Auto side ahead does not claim a draw.
   Ahead_Margin : constant := 100;

   --  At most this much non-pawn material (both sides together) is an
   --  endgame: pawn-push extensions, no late-move reductions, double think.
   Endgame_Material : constant := 2_000;

   type Color_Counts is array (Color) of Natural;

   type Summary is record
      White_Lead : Integer;        --  White's material minus Black's
      Non_Pawn   : Color_Counts;   --  knights, bishops, rooks, queens
      Queens     : Color_Counts;
   end record;

   Empty_Summary : constant Summary :=
     (White_Lead => 0, Non_Pawn => [others => 0], Queens => [others => 0]);

   --  Counts one piece of colour C and kind K into S.
   procedure Add (S : in out Summary; C : Color; K : Piece_Kind);

   function Summarise (P : Position) return Summary;

   --  C's material minus the opponent's.
   function Lead (S : Summary; C : Color) return Integer is
     (if C = White then S.White_Lead else -S.White_Lead);

   function Non_Pawn_Total (S : Summary) return Natural is
     (S.Non_Pawn (White) + S.Non_Pawn (Black));

   function Is_Endgame (S : Summary) return Boolean is
     (Non_Pawn_Total (S) <= Endgame_Material);

   --  True when C is Ahead_Margin or more ahead on material.
   function Is_Ahead (S : Summary; C : Color) return Boolean is
     (Lead (S, C) >= Ahead_Margin);

   --  Some side is ahead; Ahead_Side is that side (White when level).
   function Has_Ahead (S : Summary) return Boolean is
     (abs S.White_Lead >= Ahead_Margin);
   function Ahead_Side (S : Summary) return Color is
     (if S.White_Lead > 0 then White else Black);

   --  Shorthands on a position.
   function Material_Lead (P : Position; C : Color) return Integer is
     (Lead (Summarise (P), C));
   function Non_Pawn_Material (P : Position) return Natural is
     (Non_Pawn_Total (Summarise (P)));

   --  No enemy pawn ahead of a C pawn on Sq, on its file or the two next.
   function Is_Passed (P : Position; Sq : Square; C : Color) return Boolean;

end Chess.Material;
