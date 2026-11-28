--  v0.11 freeze baseline: 30 positions searched at a fixed depth (no node
--  or per-root-move limits), printing the best move, its score, the
--  completed depth, the nodes, the top three, and the 19-term breakdown of
--  the position as the side that just moved sees it (Evaluate).
--  Usage: baseline [depth]   (default 6)
with Ada.Text_IO;      use Ada.Text_IO;
with Ada.Command_Line; use Ada.Command_Line;
with Chess.Types;      use Chess.Types;
with Chess.Board;      use Chess.Board;
with Chess.Movegen;    use Chess.Movegen;
with Chess.Notation;   use Chess.Notation;
with Chess.Fitness;    use Chess.Fitness;
with Chess.Search;

procedure Baseline is
   type Search_Access is access Chess.Search.Search_State;
   type Keys_Access is access Chess.Search.Key_History;
   S     : constant Search_Access := new Chess.Search.Search_State;
   Keys  : constant Keys_Access := new Chess.Search.Key_History;
   Depth : constant Positive := (if Argument_Count >= 1 then Positive'Value (Argument (1)) else 6);
   type Str is access constant String;
   type Case_Rec is record
      Name, FEN : Str;
   end record;
   function C (N, F : String) return Case_Rec is ((new String'(N), new String'(F)));
   Cases : constant array (Positive range <>) of Case_Rec :=
     [C ("open: start", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"),
      C ("open: 1.e4", "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"),
      C ("open: QGD", "rnbqkbnr/ppp2ppp/4p3/3p4/2PP4/8/PP2PPPP/RNBQKBNR w KQkq - 0 3"),
      C ("open: Sicilian", "rnbqkbnr/pp1ppppp/8/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2"),
      C ("open: Italian", "r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4"),
      C ("open: seed-12345 line", "rnbqkb1r/pppp1ppp/4pn2/8/3P4/2P1P3/PP3PPP/RNBQKBNR b KQkq - 0 3"),
      C ("mid: Kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"),
      C ("mid: Italian castled", "r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7"),
      C ("mid: v0.3 game 8...", "r1b1kb1r/ppp2ppp/5n2/1N6/8/4p3/PPP2PPP/R1B1K2R b KQkq - 0 8"),
      C ("mid: QGD castled", "r2q1rk1/pp2bppp/2n1pn2/3p4/3P4/2NBPN2/PP3PPP/R2Q1RK1 w - - 0 10"),
      C ("mid: rook ending-ish", "2r3k1/pp3ppp/4p3/8/3R4/1P3P2/P5PP/6K1 w - - 0 25"),
      C ("mid: Bg4 pin", "r4rk1/1pp1qppp/p1np1n2/4p3/2B1P1b1/2NP1N2/PPP1QPPP/R4RK1 w - - 0 10"),
      C ("mid: position 3", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1"),
      C ("mid: position 4", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1"),
      C ("mid: position 5", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8"),
      C ("kcentre: 2...g5", "rnbqkbnr/pppppp1p/8/6p1/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"),
      C ("kcentre: kings e-file mv14", "r1bqk2r/ppp2ppp/2n2n2/3pp3/1b1PP3/2N2N2/PPP2PPP/R1BQKB1R w KQkq - 0 14"),
      C ("kcentre: black castled mv14", "r1bq1rk1/ppp2ppp/2n2n2/3pp3/1b1PP3/2N2N2/PPP2PPP/R1BQKB1R w KQ - 0 14"),
      C ("passed: d6 king far", "8/7k/3P4/8/8/8/5K2/8 b - - 0 87"),
      C ("passed: d7", "8/3P2k1/8/8/8/8/5K2/8 b - - 0 90"),
      C ("progress: B up clock 56", "8/5k2/3bb3/8/8/2B5/8/5K2 w - - 56 70"),
      C ("eg: KQ v K", "8/8/8/3k4/8/8/8/3QK3 w - - 0 1"),
      C ("eg: KR v K", "8/8/8/4k3/8/8/8/R3K3 w - - 0 1"),
      C ("eg: KP v K", "4k3/8/4K3/4P3/8/8/8/8 w - - 0 1"),
      C ("eg: Lucena", "1K1k4/1P6/8/8/8/8/r7/2R5 w - - 0 1"),
      C ("eg: R+3P v 3P", "6k1/5pp1/7p/8/8/8/5PPP/R5K1 w - - 0 1"),
      C ("eg: R+2P v N+2P", "8/5pk1/6p1/8/3n4/6P1/5PK1/3R4 w - - 0 1"),
      C ("eg: R v N (draw)", "8/8/8/3k4/8/4n3/8/R3K3 w - - 0 1"),
      C ("eg: KRBPP v KRP", "1r6/7p/5k2/8/8/5PP1/2B2K2/3R4 w - - 0 1"),
      C ("eg: Q v R+2P", "8/5pk1/6p1/8/8/8/r7/4Q1K1 w - - 0 1")];
begin
   Put_Line ("# baseline depth" & Depth'Image & ", default weights, TT and pruning on, no node limits");
   Put_Line ("# n | name | best | score | depth | nodes | top3 | static terms (Us = side that just moved)");
   for I in Cases'Range loop
      declare
         P  : Position;
         St : FEN_Status;
         L  : Move_List;
         R  : Chess.Search.Ranked;
         N  : Move_Count;
         T  : SAN_Text;
         V  : Term_Values;
         Sc : Integer;
         Us : Color;
         Top : String (1 .. 120) := [others => ' '];
         TL  : Natural := 0;
         procedure Add (X : String) is
         begin
            Top (TL + 1 .. TL + X'Length) := X;
            TL := TL + X'Length;
         end Add;
      begin
         Set_FEN (Cases (I).FEN.all, P, St);
         Generate_Legal (P, L);
         Keys (0) := P.Key;
         Chess.Search.Start (S.all, P, L, Default_Weights, 0, Natural'Last / 4, Depth_Limit => Depth);
         Chess.Search.Set_Limits (S.all, Natural'Last / 4, Natural'Last, Natural'Last);
         while not S.Done loop
            Chess.Search.Step (S.all, Keys.all, 1_000_000);
         end loop;
         Chess.Search.Ranking (S.all, R, N);
         for K in 1 .. Natural'Min (3, N) loop
            To_SAN (P, L, L.Items (R (K)), T);
            Add ((if K > 1 then "," else "") & T.Data (1 .. T.Len) & S.Best_Scores (R (K))'Image);
         end loop;
         To_SAN (P, L, L.Items (R (1)), T);
         Us := Opponent (P.Side);
         Evaluate (P, (Us => Us, Moved_Kind => Pawn, Was_Capture => False, Was_Promotion => False,
                       Own_Move_No => (if Us = White then P.Fullmove else Integer'Max (1, P.Fullmove - 1)),
                       Replies => L.Count, King_Replies => 0,
                       Gives_Check => In_Check (P, P.Side), Repetitions => 1),
                   Default_Weights, V, Sc);
         Put (I'Image & " | " & Cases (I).Name.all & " | " & T.Data (1 .. T.Len)
              & " |" & S.Best_Scores (R (1))'Image & " |" & S.Best_Depth'Image
              & " |" & S.Nodes'Image & " | " & Top (1 .. TL) & " |" & Sc'Image & " [");
         for X of V loop
            Put (X'Image);
         end loop;
         Put_Line (" ]");
      end;
   end loop;
end Baseline;
