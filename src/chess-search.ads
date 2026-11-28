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
with Chess.Material;

package Chess.Search is

   Max_History : constant := 12_000;
   type Key_History is array (0 .. Max_History) of Unsigned_64;

   Max_Depth  : constant := 32;
   Max_Ply    : constant := 64;           --  nominal + quiescence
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
   type Key_Array is array (1 .. Max_Moves) of Integer;     --  move-ordering keys
   type Path_Keys is array (0 .. Max_Ply) of Unsigned_64;
   type Killer_Pair is array (1 .. 2) of Move;
   type Killer_Table is array (0 .. Max_Ply) of Killer_Pair;

   --  History heuristic: per side, from-square and to-square (0x88 indices)
   --  of quiet moves that caused a cutoff; saturating, halved per iteration.
   Max_History_Key : constant := 3_999;   --  stays below the killer keys

   --  Move-ordering keys: TT move, then captures/promotions (MVV-LVA, from
   --  9_000 up), killers, then quiet moves by history (0 .. Max_History_Key).
   TT_Move_Key  : constant := 30_000;
   Killer_1_Key : constant := 5_000;
   Killer_2_Key : constant := 4_000;

   --  Pruning bounds (v0.6): null move from depth Null_Min_Depth (R = 3
   --  from Null_Deep_Depth), late-move reductions from depth LMR_Min_Depth
   --  for the LMR_First_Move-th move on. Endgame extensions stop
   --  Extension_Ply_Margin plies below Max_Ply.
   Null_Min_Depth       : constant := 3;
   Null_Deep_Depth      : constant := 7;
   LMR_Min_Depth        : constant := 3;
   LMR_First_Move       : constant := 4;
   Extension_Ply_Margin : constant := 16;
   type History_Table is array (Color, Square, Square) of Natural;

   --  Transposition table: Zobrist key -> depth, bound, score, best move.
   --  Cleared at every Start, so a think does not depend on earlier ones.
   TT_Bits : constant := 16;
   TT_Size : constant := 2 ** TT_Bits;
   type Bound_Kind is (Empty_Slot, Exact_Bound, Lower_Bound, Upper_Bound);
   type TT_Entry is record
      Key   : Unsigned_64;
      Depth : Integer range -1 .. Max_Depth;
      Bound : Bound_Kind;
      Score : Integer;
      Best  : Move;
   end record;
   type TT_Table is array (0 .. TT_Size - 1) of TT_Entry;

   --  Per-root-move node cap used when the search runs on the page's own
   --  thread (keeps ticks short); a search in a worker has no cap.
   Default_Root_Limit : constant := 60_000;

   --  v0.8 endgame search: at most this much non-pawn material (both sides,
   --  Piece_Value units) at the root counts as an endgame.
   Endgame_Material : constant := Chess.Material.Endgame_Material;   --  v0.9: was 1_500
   --  Material lead (centipawns) from which a side counts as ahead: every
   --  draw in the tree (stalemate, repetition, 50-move rule, dead position)
   --  then scores -Draw weight for it and +Draw weight for the other side
   --  (contempt from the existing weight); with nobody ahead a draw is 0.
   Ahead_Margin : constant := Chess.Material.Ahead_Margin;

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
      Node_Limit  : Natural;           --  hard stop (depth 3+): last completed depth is used
      Root_Limit  : Natural;           --  per root move, depth 3+
      Use_TT      : Boolean;
      Depth_Limit : Positive;
      TT_Hits     : Natural;
      Pruning     : Boolean;           --  null move, PVS and late-move reductions
      Endgame     : Boolean;           --  low material at the root (v0.8)
      Has_Ahead   : Boolean;           --  a side is a pawn or more up at the root
      Ahead       : Color;             --  ... that side (draws score bad for it)
      Draw_Hits   : Natural;           --  contempt draw scores returned (path-dependent)
      Null_Cuts   : Natural;
      History     : History_Table;
      TT          : TT_Table;
   end record;

   --  Prepares a search of P (the side to move's legal moves in Legal)
   --  with a node budget; history keys before the root are Keys (0 ..
   --  Plies). Finds a mate in one at once (Done, depth 1).
   --  Node_Limit is set to twice the budget and Root_Limit to the default;
   --  change them with Set_Limits.
   procedure Start
     (S : in out Search_State; P : Position; Legal : Move_List;
      W : Weight_Array; Plies : Natural; Budget : Natural;
      Use_TT : Boolean := True; Depth_Limit : Positive := Max_Depth;
      Pruning : Boolean := True)
     with Pre => Legal.Count > 0 and then Plies <= Max_History;

   --  Budget: the next depth starts only if it is expected to fit.
   procedure Set_Limits
     (S : in out Search_State; Budget, Node_Limit, Root_Limit : Natural);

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
