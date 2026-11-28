--  Integer-only host interface (D-004). The host calls ce_init (or
--  ce_new_game) first; the wasm build has no binder, so no elaboration
--  code runs. Board queries read the view position (the replay ply).
with System;
with Interfaces; use Interfaces;

package Chess.API is

   procedure Init
     with Export, Convention => C, External_Name => "ce_init";

   --  Seed (any 32-bit value) and time per player in ms (1 .. 99 min).
   procedure New_Game (Seed : Integer_32; Base_Ms : Integer_32)
     with Export, Convention => C, External_Name => "ce_new_game";

   --  Piece code at a 0x88 square of the view position: 0 empty,
   --  1 .. 6 white PNBRQK, 7 .. 12 black pnbrqk; -1 off the board.
   function Piece_At (Sq : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_piece_at";

   function Side_To_Move return Integer_32   --  0 white, 1 black (view)
     with Export, Convention => C, External_Name => "ce_side_to_move";

   function In_Check return Integer_32       --  1 if the side to move (view) is in check
     with Export, Convention => C, External_Name => "ce_in_check";

   function King_Square (Side : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_king_square";

   --  FEN of the view position as bytes at Text_Ptr; returns the length.
   function Fen_Len return Integer_32
     with Export, Convention => C, External_Name => "ce_fen_len";

   --  SAN of ply N (1-based) as bytes at Text_Ptr; returns the length.
   function SAN (N : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_san";

   function Text_Ptr return System.Address
     with Export, Convention => C, External_Name => "ce_text_ptr";

   function Hash_Hi return Unsigned_32       --  Zobrist key of the view
     with Export, Convention => C, External_Name => "ce_hash_hi";

   function Hash_Lo return Unsigned_32
     with Export, Convention => C, External_Name => "ce_hash_lo";

   function Version return Integer_32        --  Major * 100 + Minor
     with Export, Convention => C, External_Name => "ce_version";

   --  v0.7 resignation: Auto resign toggle (on after every New_Game), the
   --  side a human may resign for (-1 none), resign it (1 done), and the
   --  scores behind an Auto resignation (count, K-th oldest first, by Auto).
   procedure Set_Auto_Resign (On : Integer_32)
     with Export, Convention => C, External_Name => "ce_set_auto_resign";
   function Auto_Resign return Integer_32
     with Export, Convention => C, External_Name => "ce_auto_resign";
   --  v0.9 Debug toggle (off after every New_Game): a fixed short think
   --  per Auto move whatever the clock says.
   procedure Set_Debug (On : Integer_32)
     with Export, Convention => C, External_Name => "ce_set_debug";
   function Debug return Integer_32
     with Export, Convention => C, External_Name => "ce_debug";
   --  v0.9: 1 exactly once after the game ended (write the end files).
   function Take_End return Integer_32
     with Export, Convention => C, External_Name => "ce_take_end";
   function Resign_Side return Integer_32
     with Export, Convention => C, External_Name => "ce_resign_side";
   function Resign return Integer_32
     with Export, Convention => C, External_Name => "ce_resign";
   function Resign_Count return Integer_32
     with Export, Convention => C, External_Name => "ce_resign_count";
   function Resign_Score (K : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_resign_score";
   function Resign_By_Auto return Integer_32
     with Export, Convention => C, External_Name => "ce_resign_auto";

   procedure Set_Auto (Side : Integer_32; On : Integer_32)
     with Export, Convention => C, External_Name => "ce_set_auto";

   function Toggle_Run return Integer_32     --  returns 1 if now running
     with Export, Convention => C, External_Name => "ce_toggle_run";

   function Running return Integer_32
     with Export, Convention => C, External_Name => "ce_running";

   --  Elapsed ms; returns 1 if a move was made or the game ended.
   function Tick (Ms : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_tick";

   --  Human click on a 0x88 square; returns 1 if something changed.
   function Click (Sq : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_click";

   function Selected return Integer_32       --  selected square or -1
     with Export, Convention => C, External_Name => "ce_selected";

   function Is_Target (Sq : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_is_target";

   function Clock (Side : Integer_32) return Integer_32   --  ms left
     with Export, Convention => C, External_Name => "ce_clock";

   --  0 ongoing, 1 white mates, 2 black mates, 3 stalemate,
   --  4 white lost on time, 5 black lost on time, 6 threefold (claimed),
   --  7 fifty-move (claimed), 8 fivefold, 9 seventy-five-move,
   --  10 dead position, 11 flag fall but the opponent cannot mate,
   --  12 ply limit (safety stop).
   function Status return Integer_32
     with Export, Convention => C, External_Name => "ce_status";

   --  0 none, 1 = 1-0, 2 = 0-1, 3 = draw.
   function Result return Integer_32
     with Export, Convention => C, External_Name => "ce_result";

   --  1 if the side to move may claim a draw (threefold or 50 moves).
   function Can_Claim return Integer_32
     with Export, Convention => C, External_Name => "ce_can_claim";

   procedure Claim
     with Export, Convention => C, External_Name => "ce_claim";

   --  Square waiting for a promotion choice, or -1.
   function Pending_Promotion return Integer_32
     with Export, Convention => C, External_Name => "ce_pending_promo";

   --  1 queen, 2 rook, 3 bishop, 4 knight; returns 1 if the move was made.
   function Promote (Choice : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_promote";

   --  Fitness weights (terms in Chess.Fitness order).
   function Term_Count return Integer_32
     with Export, Convention => C, External_Name => "ce_term_count";

   function Weight (Side : Integer_32; T : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_weight";

   function Weights_Hash_Hi (Side : Integer_32) return Unsigned_32
     with Export, Convention => C, External_Name => "ce_weights_hash_hi";

   function Weights_Hash_Lo (Side : Integer_32) return Unsigned_32
     with Export, Convention => C, External_Name => "ce_weights_hash_lo";

   --  What happened on ply N (1-based).
   function Ply_Think (N : Integer_32) return Integer_32   --  ms of clock used
     with Export, Convention => C, External_Name => "ce_ply_think";

   function Ply_Auto (N : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_auto";

   function Ply_Legal (N : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_legal";

   function Ply_Score (N : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_score";

   function Ply_Term (N : Integer_32; T : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_term";

   function Ply_Cands (N : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_cands";

   --  SAN of candidate K of ply N as bytes at Text_Ptr; returns the length.
   function Ply_Cand_SAN (N : Integer_32; K : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_cand_san";

   --  Expected best reply to candidate K of ply N, as bytes at Text_Ptr.
   function Ply_Cand_Reply (N : Integer_32; K : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_cand_reply";

   function Ply_Depth (N : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_depth";

   function Ply_Nodes (N : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_nodes";

   --  The Auto think in progress (side to move).
   function Think_Active return Integer_32
     with Export, Convention => C, External_Name => "ce_think_active";

   function Think_Depth return Integer_32      --  last completed depth
     with Export, Convention => C, External_Name => "ce_think_depth";

   function Think_Nodes return Integer_32
     with Export, Convention => C, External_Name => "ce_think_nodes";

   --  Current best move / its expected reply as SAN at Text_Ptr (length).
   function Think_Best return Integer_32
     with Export, Convention => C, External_Name => "ce_think_best";

   function Think_Reply return Integer_32
     with Export, Convention => C, External_Name => "ce_think_reply";

   function Think_Score return Integer_32
     with Export, Convention => C, External_Name => "ce_think_score";

   function Ply_Cand_Score (N : Integer_32; K : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_ply_cand_score";

   function Plies return Integer_32
     with Export, Convention => C, External_Name => "ce_plies";

   function View_Ply return Integer_32
     with Export, Convention => C, External_Name => "ce_view_ply";

   --  0 start, 1 back, 2 forward, 3 end.
   procedure Navigate (Cmd : Integer_32)
     with Export, Convention => C, External_Name => "ce_nav";

   --  Shows the position after ply N (scoresheet click); clamped.
   procedure Navigate_To (N : Integer_32)
     with Export, Convention => C, External_Name => "ce_nav_to";

   --  From / to square of the last move in the view, or -1.
   function Last_From return Integer_32
     with Export, Convention => C, External_Name => "ce_last_from";

   function Last_To return Integer_32
     with Export, Convention => C, External_Name => "ce_last_to";

   function Legal_Count return Integer_32    --  legal moves in the latest position
     with Export, Convention => C, External_Name => "ce_legal_count";

   function Seed return Integer_32
     with Export, Convention => C, External_Name => "ce_seed";


   --  Worker protocol (v0.5). The page runs a second instance of this
   --  module in a Web Worker: it replays the game (Move_Code / Play_Code),
   --  searches (Search_*), and the page installs the root results into the
   --  game here (Result_Set / Result_Finish); the game then picks and plays.
   procedure Set_External (On : Integer_32)
     with Export, Convention => C, External_Name => "ce_set_external";

   procedure Set_Fixed_Nodes (N : Integer_32)
     with Export, Convention => C, External_Name => "ce_set_fixed_nodes";

   --  1 when the side to move waits for a worker result.
   function Think_Pending return Integer_32
     with Export, Convention => C, External_Name => "ce_think_pending";

   function Think_Budget return Integer_32
     with Export, Convention => C, External_Name => "ce_think_budget";

   function Think_Hard_Ms return Integer_32
     with Export, Convention => C, External_Name => "ce_think_hard_ms";
   function Think_Target_Ms return Integer_32
     with Export, Convention => C, External_Name => "ce_think_target_ms";

   --  Move of ply N as From + 128 * To + 16384 * Kind + 131072 * Promo.
   function Move_Code (N : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_move_code";

   --  Plays the legal move with that code; 1 if played.
   function Play_Code (Code : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_play_code";

   --  Starts a search of the current position (no per-root-move cap);
   --  returns 1 if already done (mate in one).
   function Search_Start (Budget, Node_Limit : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_search_start";

   function Search_Step (Slice : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_search_step";

   procedure Search_Limits (Budget, Node_Limit : Integer_32)
     with Export, Convention => C, External_Name => "ce_search_limits";

   --  Root results of the last completed depth (I = legal move index).
   function Result_Count return Integer_32
     with Export, Convention => C, External_Name => "ce_sr_count";
   function Result_Score (I : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_sr_score";
   function Result_Exact (I : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_sr_exact";
   function Result_Reply (I : Integer_32) return Integer_32      --  move code or -1
     with Export, Convention => C, External_Name => "ce_sr_reply";
   function Result_Depth return Integer_32
     with Export, Convention => C, External_Name => "ce_sr_depth";
   function Result_Nodes return Integer_32
     with Export, Convention => C, External_Name => "ce_sr_nodes";
   function Result_TT_Hits return Integer_32
     with Export, Convention => C, External_Name => "ce_sr_tt_hits";

   procedure Result_Set (I, Score, Exact, Reply : Integer_32)
     with Export, Convention => C, External_Name => "ce_sr_set";

   --  Accepts the installed results if Count matches the legal moves;
   --  returns 1 if accepted.
   function Result_Finish (Count, Depth, Nodes : Integer_32) return Integer_32
     with Export, Convention => C, External_Name => "ce_sr_finish";

end Chess.API;
