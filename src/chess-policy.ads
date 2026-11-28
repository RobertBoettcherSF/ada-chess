--  v0.11: the game's decisions as pure functions of plain numbers, with no
--  state and no side effects: think time from the clock (including the
--  endgame double time), the Auto pace, the node budget, the resignation
--  rule and the Auto draw claim. Chess.Game gathers the inputs and acts.
package Chess.Policy with Pure is

   --  Time use (v0.8 / v0.9 / v0.10). Moves still to play are assumed to be
   --  Moves_To_Go at the start, one fewer per own move, never fewer than
   --  Min_Moves_Left, and in long games at least Long_Game_Pct % of the own
   --  moves played so far. A think gets at least Min_Think_Ms while the
   --  usable clock covers Floor_Moves of them, and never plans or runs past
   --  Max_Think_Pct % of the clock (Max_Target_Ms at most).
   Reserve_Ms       : constant := 10_000;   --  never planned into a think
   Moves_To_Go      : constant := 60;
   Min_Moves_Left   : constant := 40;
   Long_Game_Pct    : constant := 75;
   Min_Think_Ms     : constant := 1_000;
   Floor_Moves      : constant := 30;
   Max_Think_Pct    : constant := 5;
   Max_Target_Ms    : constant := 60_000;
   --  v0.10: a simplified endgame with more than Endgame_Clock_Ms left
   --  thinks twice as long (the same x2 as a critical position, not on top).
   Endgame_Clock_Ms : constant := 60_000;
   Opening_Moves    : constant := 4;        --  fullmoves 1 .. 4 think half as long
   --  v0.9 Debug: a fixed short think (and pause) per Auto move.
   Debug_Think_Ms   : constant := 100;
   Auto_Interval    : constant := 500;      --  ms between Auto moves
   Min_Pace_Ms      : constant := 50;
   --  v0.7 resignation: Resign_Moves own searches in a row scoring at most
   --  Resign_Score (mate scores against included), opponent able to mate.
   Resign_Score     : constant := -700;
   Resign_Moves     : constant := 5;

   --  What the think-time rule looks at, for the side to move.
   type Think_Input is record
      Clock_Ms : Natural;      --  its clock
      Fullmove : Positive;     --  the position's fullmove number
      Critical : Boolean;      --  in check, or the last move was a capture
      Endgame  : Boolean;      --  Chess.Material.Is_Endgame
      Debug    : Boolean;
   end record;

   --  At most Max_Think_Pct % of the clock and Max_Target_Ms.
   function Think_Cap_Ms (Clock_Ms : Natural) return Natural is
     (Natural'Min (Clock_Ms / 100 * Max_Think_Pct, Max_Target_Ms));

   function Think_Target_Ms (T : Think_Input) return Natural;

   --  1.5 x the target, under the same cap.
   function Think_Hard_Ms (T : Think_Input) return Natural is
     (if T.Debug then Debug_Think_Ms
      else Natural'Min (Think_Target_Ms (T) * 3 / 2, Think_Cap_Ms (T.Clock_Ms)));

   --  Minimum time between Auto moves: Auto_Interval, less inside the
   --  reserve (clock / 40, at least Min_Pace_Ms) so a long game cannot
   --  flag; at most Debug_Think_Ms in Debug.
   function Pace_Ms (Clock_Ms : Natural; Debug : Boolean) return Natural is
     (Natural'Min
        ((if Clock_Ms > Reserve_Ms then Auto_Interval else Natural'Max (Min_Pace_Ms, Clock_Ms / 40)),
         (if Debug then Debug_Think_Ms else Natural'Last)));

   --  Node budget: Fixed_Nodes when set (seeded replays; 0 when the target
   --  is 0, i.e. inside the reserve), else Target * Nodes_Per_Ms.
   function Think_Budget (Target, Fixed_Nodes, Nodes_Per_Ms : Natural) return Natural is
     (if Fixed_Nodes > 0 then (if Target = 0 then 0 else Fixed_Nodes)
      else Target * Nodes_Per_Ms);

   --  Own Auto searches in a row at or below Resign_Score after Score.
   function Next_Bad_Run (Run : Natural; Score : Integer) return Natural is
     (if Score <= Resign_Score then Natural'Min (Run + 1, Resign_Moves) else 0);

   function Should_Resign (Bad_Run : Natural; Opponent_Can_Mate : Boolean) return Boolean is
     (Bad_Run >= Resign_Moves and then Opponent_Can_Mate);

   --  v0.9: an Auto side claims an available draw unless it is ahead.
   function Auto_Claims (Can_Claim, Side_Is_Ahead : Boolean) return Boolean is
     (Can_Claim and then not Side_Is_Ahead);

end Chess.Policy;
