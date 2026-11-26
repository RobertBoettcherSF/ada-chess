--  Stepwise iterative-deepening alpha-beta (negamax) over the fitness.
--  The root is searched one root move at a time so the host can spread a
--  long think over many ticks; all decisions depend on node counts only,
--  never on wall-clock time, so native and WebAssembly runs agree.
--
--  Leaf value (side to move S, the last move made by the opponent M):
--    Bonus (S's view of the move bonuses earlier on the path)
--    - Evaluate (position, context of M's last move)
--  Move bonuses are the move-only fitness terms (pawn capture, check,
--  promotion), so they survive deeper search; all other terms are read
--  from the leaf position. Captures (and check evasions) are searched
--  past the nominal depth (quiescence). Mates score Mate_Value - ply.
with Interfaces; use Interfaces;
with Chess.Types; use Chess.Types;
with Chess.Board; use Chess.Board;
with Chess.Movegen; use Chess.Movegen;
with Chess.Fitness; use Chess.Fitness;

package Chess.Search is

   Max_History : constant := 12_000;
   type Key_History is array (0 .. Max_History) of Unsigned_64;

   Max_Depth  : constant := 12;
   Max_Ply    : constant := 40;           --  nominal + quiescence
   Mate_Value : constant := 1_000_000;
   Infinity   : constant := 2_000_000;
   Max_Cands  : constant := 3;

   subtype Score is Integer range -Infinity .. Infinity;

   function Is_Mate_Score (V : Integer) return Boolean is
     (abs V >= Mate_Value - 1_000);

   type Score_Array is array (1 .. Max_Moves) of Integer;
   type Flag_Array is array (1 .. Max_Moves) of Boolean;
   type Reply_Array is array (1 .. Max_Moves) of Move;
   type Order_Array is array (1 .. Max_Moves) of Move_Count;
   type Path_Keys is array (0 .. Max_Ply) of Unsigned_64;
   type Killer_Pair is array (1 .. 2) of Move;
   type Killer_Table is array (0 .. Max_Ply) of Killer_Pair;

   type Search_State is record
      Active      : Boolean;
      Done        : Boolean;
      Root        : Position;
      Legal       : Move_List;
      W           : Weight_Array;
      Hist_Plies  : Natural;      --  game plies before the root
      Depth       : Natural;      --  iteration in progress
      Next        : Natural;      --  position in Order of the next root move
      Order       : Order_Array;
      Scores      : Score_Array;       --  current iteration
      Exact       : Flag_Array;
      Replies     : Reply_Array;
      Has_Reply   : Flag_Array;
      Best_Depth  : Natural;      --  last completed iteration
      Best_Scores : Score_Array;
      Best_Exact  : Flag_Array;
      Best_Replies : Reply_Array;
      Best_Has_Reply : Flag_Array;
      Mate_In_One : Move_Count;
      Nodes       : Natural;
      Budget      : Natural;
      Iter_Start  : Natural;
      Path        : Path_Keys;
      Killers     : Killer_Table;      --  quiet moves that caused a cutoff, per ply
   end record;

   --  Prepares a search of P (the side to move's legal moves in Legal)
   --  with a node budget; history keys before the root are Keys (0 ..
   --  Plies). Finds a mate in one at once (Done, depth 1).
   procedure Start
     (S : in out Search_State; P : Position; Legal : Move_List;
      W : Weight_Array; Plies : Natural; Budget : Natural)
     with Pre => Legal.Count > 0 and then Plies <= Max_History;

   --  Searches root moves until Slice nodes are used (whole root moves
   --  only) or the search is done.
   procedure Step
     (S : in out Search_State; Keys : Key_History; Slice : Natural)
     with Pre => S.Active;

   --  Ends the search now (keeps the last completed iteration).
   procedure Stop (S : in out Search_State);

   --  Exact-scored root moves of the last completed iteration, best first.
   --  Count is at least 1.
   type Ranked is array (1 .. Max_Moves) of Move_Count;
   procedure Ranking (S : Search_State; R : out Ranked; Count : out Move_Count)
     with Pre => S.Best_Depth > 0;

   --  Planning rate (nodes per ms of think time) for budgets and slices.
   Nodes_Per_Ms : constant := 200;   --  conservative for WebAssembly in a browser

end Chess.Search;
