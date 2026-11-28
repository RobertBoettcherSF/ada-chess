--  Fitness v1: an integer weighted sum of terms, scored for the side that
--  just moved (Us), on the position after its move (Them to move).
--  Score = sum over terms of Weight (T) * Feature (T) / 100, in centipawns.
with Interfaces; use Interfaces;
with Chess.Types; use Chess.Types;
with Chess.Board; use Chess.Board;

package Chess.Fitness is

   --  Term order is part of the host ABI and the report files.
   type Term is
     (Material,          --  our minus their material, centipawns
      Pawn_Advance,      --  our minus their pawn ranks advanced
      Pawn_Capture,      --  1 if a pawn captured (an honour, even if recaptured)
      Centre_Pawns,      --  d/e pawns moved, ours minus theirs, during our first 4 moves
      Knight_Develop,    --  knights out (c/f file = 2), ours minus theirs, first 4 moves
      King_Pressure,     --  attacks on the enemy king zone (3x3), ours minus theirs
      King_Confinement,  --  8 minus the enemy king's legal moves
      Check,             --  1 if the enemy king is in check
      Hinder_Mobility,   --  minus the opponent's legal moves
      Hinder_Develop,    --  opponent minors still at home minus ours
      Hanging,           --  minus our largest loss to one capture (pawns exempt)
      Promotion,         --  1 if the move promotes
      Mate,              --  1 if the move mates
      Draw,              --  a draw: -1 a pawn or more ahead, +1 behind, 0 level (only term)
      Mop_Up,            --  v0.9: far ahead in the endgame: enemy king to the edge, own king near
      Develop_Order,     --  v0.9: early king walk / queen or rook out before the minors, theirs minus ours
      Progress,          --  v0.10: side >= 100 ahead: minus the halfmove clock (0 .. 100), ours minus theirs
      Passed_Pawn,       --  v0.10: passed pawns on the 6th (1) / 7th (2), +2 outside the enemy king's square
      King_Centre);      --  v0.10: uncastled king in the centre with queens on / f-g-h pawns pushed before castling, theirs minus ours

   type Weight_Array is array (Term) of Integer range -1_000_000 .. 1_000_000;
   type Term_Values is array (Term) of Integer;

   --  Per-term weights in hundredths (100 = 1 centipawn per feature unit).
   Default_Weights : constant Weight_Array :=
     [Material => 100, Pawn_Advance => 600, Pawn_Capture => 4_000,
      Centre_Pawns => 3_000, Knight_Develop => 2_500, King_Pressure => 800,
      King_Confinement => 600, Check => 2_000, Hinder_Mobility => 200,
      Hinder_Develop => 500, Hanging => 90, Promotion => 2_000,
      Mate => 10_000_00, Draw => 30_000, Mop_Up => 600, Develop_Order => 3_000,
      Progress => 50, Passed_Pawn => 2_500, King_Centre => 1_000];

   --  v0.9 term conditions.
   Mop_Lead       : constant := 200;    --  material lead for Mop_Up ...
   Mop_Their_Max  : constant := 500;    --  ... the opponent has at most a rook's worth of pieces
   Mop_Own_Min    : constant := 500;    --  ... and we have at least a rook's worth to mate with
   Develop_Moves  : constant := 12;     --  queen/rook part: own moves 1 .. 12, a minor still home
   King_Walk_Material : constant := 1_300;  --  king part: opponent pieces (non-pawn) at least this
   --  v0.10 term conditions.
   Progress_Lead  : constant := 100;    --  Progress: material lead from which the clock counts
   Centre_Moves   : constant := 12;     --  King_Centre: d/e/f-file king counts after own move 12

   --  Default weights changed by up to +-Percent each, from the RNG state.
   procedure Jitter
     (W : in out Weight_Array; Rng : in out Unsigned_64; Percent : Natural);

   function Hash (W : Weight_Array) return Unsigned_64;

   --  Context of one candidate move, filled by the caller.
   type Move_Context is record
      Us             : Color;
      Moved_Kind     : Piece_Kind;
      Was_Capture    : Boolean;
      Was_Promotion  : Boolean;
      Own_Move_No    : Positive;     --  fullmove number of our move
      Replies        : Natural;      --  Them's legal moves after the move
      King_Replies   : Natural;      --  of those, moves of Them's king
      Gives_Check    : Boolean;
      Repetitions    : Positive;     --  occurrences of the new position
   end record;

   --  P is the position after the move (Them to move).
   procedure Evaluate
     (P : Position; Ctx : Move_Context; W : Weight_Array;
      Values : out Term_Values; Score : out Integer);

   function Piece_Value (K : Piece_Kind) return Natural is
     (case K is
         when Pawn => 100, when Knight => 320, when Bishop => 330,
         when Rook => 500, when Queen => 900, when King => 0);

end Chess.Fitness;
