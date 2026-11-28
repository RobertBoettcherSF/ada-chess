--  One game: positions, move history with SAN, clocks, run/pause, Auto
--  sides (stepwise iterative-deepening search over the fitness, spread over
--  ticks, at least Auto_Interval ms per move, ties broken by the seeded
--  RNG), human clicks with a promotion choice, draw rules, replay.
--  The host only forwards elapsed time, clicks and button presses.
with Interfaces; use Interfaces;
with Chess.Types; use Chess.Types;
with Chess.Board; use Chess.Board;
with Chess.Movegen; use Chess.Movegen;
with Chess.Notation; use Chess.Notation;
with Chess.Fitness; use Chess.Fitness;
with Chess.Search;

package Chess.Game is

   --  Far above any game the 75-move and fivefold rules allow in practice;
   --  Ply_Limit is a safety stop only.
   Max_Plies     : constant := Chess.Search.Max_History;
   Auto_Interval : constant := 500;      --  ms between Auto moves
   Max_Tick      : constant := 10_000;   --  longest elapsed time per tick
   Max_Clock     : constant := 99 * 60 * 1_000;
   Max_Cands     : constant := 3;        --  candidates kept per Auto move
   Jitter_Percent : constant := 5;
   Reserve_Ms    : constant := 10_000;   --  never planned into a think
   --  v0.9 time use: moves still to play are assumed to be Moves_To_Go at
   --  the start, one fewer per own move, never fewer than Min_Moves_Left,
   --  and in long games at least Long_Game_Pct % of the own moves played
   --  so far (a game at move 100 plans for 75 more). A think gets at least
   --  Min_Think_Ms while the usable clock covers Floor_Moves of them. One
   --  think never plans or runs past Max_Think_Pct % of the clock.
   Moves_To_Go   : constant := 60;
   Min_Moves_Left : constant := 40;
   Long_Game_Pct : constant := 75;
   Min_Think_Ms  : constant := 1_000;
   Floor_Moves   : constant := 30;
   Max_Think_Pct : constant := 5;
   --  v0.10: in a simplified endgame (non-pawn material of both sides at
   --  most Chess.Search.Endgame_Material) with more than Endgame_Clock_Ms
   --  left, a think may use twice the normal allocation (not on top of the
   --  critical-position doubling; the 5 % cap and the reserve still hold).
   Endgame_Clock_Ms : constant := 60_000;
   Max_Target_Ms : constant := 60_000;
   --  v0.9 Debug: a fixed short think (and pause) per Auto move whatever
   --  the clock says.
   Debug_Think_Ms : constant := 100;
   --  Auto resigns after Resign_Moves own searches in a row scoring at
   --  most Resign_Score (centipawns; mate scores against included), unless
   --  the opponent cannot mate on material.
   Resign_Score  : constant := -700;
   Resign_Moves  : constant := 5;

   subtype Ply_Count is Natural range 0 .. Max_Plies;
   subtype Clock_Ms is Natural range 0 .. Max_Clock;
   subtype Selection is Integer range -1 .. 127;

   type Status_Kind is
     (Ongoing, White_Mates, Black_Mates, Stalemate,
      White_Flag_Fall, Black_Flag_Fall,           --  0-1 / 1-0 on time
      Draw_Threefold, Draw_Fifty,                 --  claimed
      Draw_Fivefold, Draw_Seventy_Five,           --  automatic
      Draw_Dead_Position, Draw_Flag_No_Mate,      --  flag fall, opponent cannot mate
      Ply_Limit,
      White_Resigns, Black_Resigns);              --  0-1 / 1-0

   type Result_Kind is (None, White_Wins, Black_Wins, Drawn);

   function Result_Of (S : Status_Kind) return Result_Kind is
     (case S is
         when Ongoing => None,
         when White_Mates | Black_Flag_Fall | Black_Resigns => White_Wins,
         when Black_Mates | White_Flag_Fall | White_Resigns => Black_Wins,
         when others => Drawn);

   type Nav_Command is (To_Start, Back, Forward, To_End);

   type Candidate is record
      SAN   : SAN_Text;
      Reply : SAN_Text;              --  expected best reply (may be empty)
      Score : Integer;
   end record;
   type Candidate_Array is array (1 .. Max_Cands) of Candidate;

   --  What the side to move did on one ply (for the per-side reports).
   type Ply_Info is record
      Think_Ms : Clock_Ms;          --  clock time used on the move
      Auto     : Boolean;
      N_Legal  : Move_Count;
      Score    : Integer;           --  search score of the chosen move (Auto)
      Depth    : Natural;           --  completed search depth (1 = mate in one)
      Nodes    : Natural;
      N_Cands  : Natural range 0 .. Max_Cands;
      Cands    : Candidate_Array;   --  best first
      Values   : Term_Values;       --  term breakdown right after the chosen move
   end record;

   type Move_History is array (1 .. Max_Plies) of Move;
   type SAN_History is array (1 .. Max_Plies) of SAN_Text;
   type Info_History is array (1 .. Max_Plies) of Ply_Info;
   subtype Key_History is Chess.Search.Key_History;
   type Clocks is array (Color) of Clock_Ms;
   type Auto_Flags is array (Color) of Boolean;
   type Side_Weights is array (Color) of Weight_Array;
   type Score_Window is array (1 .. Resign_Moves) of Integer;   --  oldest first
   type Side_Windows is array (Color) of Score_Window;
   type Side_Counts is array (Color) of Natural;

   type Game_State is record
      Start    : Position;
      Current  : Position;
      View     : Position;           --  position after View_Ply plies
      Plies    : Ply_Count;
      View_Ply : Ply_Count;
      Moves    : Move_History;
      SANs     : SAN_History;
      Infos    : Info_History;
      Keys     : Key_History;        --  Keys (N): key after N plies
      Legal    : Move_List;          --  legal moves in Current
      Clock    : Clocks;
      Turn_Clock : Clock_Ms;         --  side to move's clock at turn start
      Auto     : Auto_Flags;
      W        : Side_Weights;
      Running  : Boolean;
      Waited   : Natural;            --  ms since the last move
      Rng      : Unsigned_64;
      Seed     : Unsigned_64;
      Status   : Status_Kind;
      Selected : Selection;          --  square of a human's chosen piece
      Promo_To : Selection;          --  target waiting for a promotion choice
      External : Boolean;            --  a host worker searches (see Chess.API)
      Fixed_Nodes : Natural;         --  > 0: node budget per move (seeded replays)
      Auto_Resign : Boolean;         --  Auto sides resign (always on in the page; off for test tools)
      Debug    : Boolean;            --  v0.9: Debug_Think_Ms per Auto move, clock ignored
      End_Taken : Boolean;           --  v0.9: the game end was handed to the host once
      Bad_Run  : Side_Counts;        --  own Auto searches in a row <= Resign_Score
      Last_Scores : Side_Windows;    --  last Resign_Moves own Auto search scores
      Resign_N : Natural range 0 .. Resign_Moves;  --  scores behind a resignation
      Resign_Scores : Score_Window;  --  (0 for a human resignation)
      Resign_Auto : Boolean;
      Search   : Chess.Search.Search_State;   --  Auto think in progress
   end record;

   function Is_Consistent (G : Game_State) return Boolean is
     (G.View_Ply <= G.Plies and then Is_Valid (G.Current)
      and then Is_Valid (G.View));

   --  G is in out so the large history arrays are not copied or cleared.
   procedure New_Game (G : in out Game_State; Seed : Unsigned_64; Base_Ms : Clock_Ms)
     with Post => Is_Consistent (G) and then G.Plies = 0
                  and then G.Status = Ongoing and then not G.Running;

   procedure Toggle_Run (G : in out Game_State)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   procedure Set_Auto (G : in out Game_State; C : Color; On : Boolean);

   procedure Set_Auto_Resign (G : in out Game_State; On : Boolean);

   procedure Set_Debug (G : in out Game_State; On : Boolean);

   --  v0.9: True exactly once per game, on the first call after the game
   --  ended in any way (mate, stalemate, claims, automatic draws, dead
   --  position, resignation, flag fall, ply limit); the host then writes
   --  the end-of-game files. New_Game re-arms it.
   procedure Take_End (G : in out Game_State; Due : out Boolean);

   --  The side a human may resign for: the only human side, or the side
   --  to move when both are human; none (-1) when the game is over or both
   --  sides are Auto.
   function Human_Resign_Side (G : Game_State) return Integer;

   --  Resigns for Human_Resign_Side (nothing if none).
   procedure Resign_Human (G : in out Game_State)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   --  The resignation rule on the last Resign_Moves scores (exposed for
   --  the smoke test): Bad_Run reached Resign_Moves and Them can mate.
   function Should_Resign (G : Game_State; Side : Color) return Boolean;

   procedure Tick (G : in out Game_State; Ms : Natural; Changed : out Boolean)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   procedure Click (G : in out Game_State; Sq : Square; Changed : out Boolean)
     with Pre => Is_Consistent (G) and then Is_On_Board (Sq),
          Post => Is_Consistent (G);

   --  Finishes a pending promotion with Queen, Rook, Bishop or Knight.
   procedure Promote (G : in out Game_State; Kind : Piece_Kind; Changed : out Boolean)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   function Is_Target (G : Game_State; Sq : Square) return Boolean;

   --  Threefold repetition or 50-move rule available to the side to move.
   function Can_Claim (G : Game_State) return Boolean;

   --  v0.9: an Auto side claims an available draw unless it is ahead on
   --  material by Chess.Search.Ahead_Margin or more (then it plays on).
   function Auto_Claims (G : Game_State) return Boolean;

   procedure Claim_Draw (G : in out Game_State)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   function Repetitions (G : Game_State) return Positive;

   procedure Navigate (G : in out Game_State; Cmd : Nav_Command)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   --  Shows the position after ply Ply (clamped to 0 .. Plies), as the
   --  scoresheet does when a move is clicked; pauses like Navigate.
   procedure Navigate_To (G : in out Game_State; Ply : Natural)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   --  Plays legal move Index of Current.
   procedure Play (G : in out Game_State; Index : Positive)
     with Pre => Is_Consistent (G) and then Index <= G.Legal.Count
                 and then G.Status = Ongoing and then G.Plies < Max_Plies,
          Post => Is_Consistent (G) and then G.Plies = G.Plies'Old + 1;

   --  Planned think time for the side to move (from its clock), and the
   --  node budget (Target * Nodes_Per_Ms, or Fixed_Nodes when set).
   function Think_Target_Ms (G : Game_State) return Natural;
   --  Hard stop for the think (the worker stops the search there):
   --  1.5 x the target, at most Max_Think_Pct % of the clock.
   function Think_Hard_Ms (G : Game_State) return Natural;
   --  Minimum time between Auto moves: Auto_Interval, less inside the
   --  reserve (clock / 40, at least 50 ms) so a long game cannot flag.
   function Pace_Ms (G : Game_State) return Natural;
   function Think_Budget (G : Game_State) return Natural;

   --  The Auto choice for the side to move, searched to the end in one call
   --  (the same search Tick spreads over ticks): mate in one first, ties
   --  broken by the RNG. Fills Info (no move is played).
   procedure Choose
     (G : in out Game_State; Index : out Positive; Info : out Ply_Info)
     with Pre => Is_Consistent (G) and then G.Legal.Count > 0,
          Post => Is_Consistent (G) and then Index <= G.Legal.Count;

end Chess.Game;
