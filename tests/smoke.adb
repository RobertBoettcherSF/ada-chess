--  Native smoke (D-027): calls every unit once with contracts on.
--  Prints SMOKE OK, or FAIL lines and exits with status 1.
with Ada.Command_Line;
with Ada.Text_IO;   use Ada.Text_IO;
with Interfaces;    use Interfaces;
with Chess;
with Chess.Types;   use Chess.Types;
with Chess.Board;   use Chess.Board;
with Chess.API;
with Chess.Movegen;  use Chess.Movegen;
with Chess.Notation; use Chess.Notation;
with Chess.Game;     use Chess.Game;
with Chess.Random;
with Chess.Zobrist;
with Chess.Fitness;  use Chess.Fitness;
with Chess.Rules;
with Chess.Search;

procedure Smoke is

   Failures : Natural := 0;

   procedure Check (Ok : Boolean; What : String) is
   begin
      if Ok then
         Put_Line ("ok   " & What);
      else
         Put_Line ("FAIL " & What);
         Failures := Failures + 1;
      end if;
   end Check;

   function Text_Of (F : FEN_Text) return String is (F.Data (1 .. F.Len));

   procedure Round_Trip (FEN : String; Name : String) is
      P  : Position;
      St : FEN_Status;
   begin
      Set_FEN (FEN, P, St);
      Check (St = OK, Name & ": FEN parses");
      Check (St = OK and then Text_Of (Get_FEN (P)) = FEN,
             Name & ": FEN round trip");
   end Round_Trip;

   --  Plays the legal move whose SAN is Text; False if there is none.
   function Play_SAN (G : in out Game_State; Text : String) return Boolean is
      Cur : Position := G.Current;
      T   : SAN_Text;
   begin
      for I in 1 .. G.Legal.Count loop
         To_SAN (Cur, G.Legal, G.Legal.Items (I), T);
         if T.Data (1 .. T.Len) = Text then
            Play (G, I);
            return True;
         end if;
      end loop;
      return False;
   end Play_SAN;

   function Play_Line (G : in out Game_State; Line : String) return Boolean is
      First : Positive := Line'First;
   begin
      for K in Line'Range loop
         if Line (K) = ' ' or else K = Line'Last then
            if not Play_SAN (G, Line (First .. (if Line (K) = ' ' then K - 1 else K))) then
               Put_Line ("     no legal move " & Line (First .. (if Line (K) = ' ' then K - 1 else K)));
               return False;
            end if;
            First := K + 1;
         end if;
      end loop;
      return True;
   end Play_Line;

   function SAN_Of (G : Game_State; N : Positive) return String is
     (G.SANs (N).Data (1 .. G.SANs (N).Len));

   Start : constant Position := Start_Position;
   P     : Position;
   St    : FEN_Status;
   Count : Natural := 0;
begin
   --  Chess.Types
   for F in File_Index loop
      for R in Rank_Index loop
         if File_Of (Make_Square (F, R)) = F and then Rank_Of (Make_Square (F, R)) = R then
            Count := Count + 1;
         end if;
      end loop;
   end loop;
   Check (Count = 64, "64 squares map to file/rank and back");
   Check (not Is_On_Board (8) and then Is_On_Board (119), "0x88 off-board test");
   Check (Make_Piece (Black, Queen) = B_Queen and then Kind_Of (W_King) = King,
          "piece codes");

   --  Chess.Board
   Check (Is_Valid (Start), "start position is valid");
   Check (Text_Of (Get_FEN (Start)) = Start_FEN, "start position FEN");
   Count := 0;
   for S in Square loop
      if Is_On_Board (S) and then Piece_At (Start, S) /= Empty then
         Count := Count + 1;
      end if;
   end loop;
   Check (Count = 32, "start position has 32 pieces");
   Round_Trip (Start_FEN, "start");
   Round_Trip ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
               "Kiwipete");
   Round_Trip ("rnbqkbnr/ppp1p1pp/8/3pPp2/8/8/PPPP1PPP/RNBQKBNR w KQkq f6 0 3",
               "en passant");
   Set_FEN ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -", P, St);
   Check (St = OK and then P.Halfmove = 0 and then P.Fullmove = 1,
          "four-field FEN defaults the counters");
   Set_FEN ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNX w KQkq - 0 1", P, St);
   Check (St = Bad_Placement and then Is_Valid (P), "bad piece letter rejected");
   Set_FEN ("8/8/8/8/8/8/8/K7 w - - 0 1", P, St);
   Check (St = Bad_Position, "missing black king rejected");
   Set_FEN ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR x KQkq - 0 1", P, St);
   Check (St = Bad_Side, "bad side to move rejected");
   Check (Board_Hash (Start) = Full_Key (Start)
          and then Board_Hash (Start) /= 0, "Zobrist key of the start position");
   Check (Chess.Zobrist.Piece_Key (W_Pawn, 0) /= Chess.Zobrist.Piece_Key (W_Pawn, 1),
          "Zobrist keys differ per square");

   --  Chess.Movegen
   declare
      Q : Position := Start;
      L : Move_List;
      U : Undo_Info;
   begin
      Generate_Legal (Q, L);
      Check (L.Count = 20 and then not In_Check (Q, White), "20 legal moves at the start");
      Make_Move (Q, L.Items (Find (L, 16#14#, 16#34#, Empty)), U);
      Check (not Q.Has_EP and then Q.Key = Full_Key (Q),
             "e4 sets no en-passant square without an enemy pawn beside it; key kept");
      Unmake_Move (Q, (From => 16#14#, To => 16#34#, Kind => Double_Push, Promo => Empty), U);
      Check (Q = Start, "unmake restores the position");
   end;

   --  Chess.Random
   declare
      A, B : Unsigned_64 := 42;
      I, J : Positive;
   begin
      Chess.Random.Pick (A, 20, I);
      Chess.Random.Pick (B, 20, J);
      Check (I = J and then I <= 20, "seeded picks repeat");
   end;

   --  Chess.Notation and Chess.Game
   declare
      G : Game_State;
      Changed : Boolean;
      First_Line : String (1 .. 40);
      Len : Natural := 0;
   begin
      New_Game (G, 7, 600_000);
      Check (Play_Line (G, "d4 d5 c4 dxc4") and then SAN_Of (G, 4) = "dxc4",
             "SAN 1.d4 d5 2.c4 dxc4");
      New_Game (G, 7, 600_000);
      Check (Play_Line (G, "f3 e5 g4 Qh4#") and then G.Status = Black_Mates
             and then not G.Running, "fool's mate: Qh4# and black wins");
      New_Game (G, 7, 600_000);
      Check (Play_Line (G, "e3 a5 Qh5 Ra6 Qxa5 h5 h4 Rah6 Qxc7 f6 Qxd7+ Kf7 Qxb7 Qd3 Qxb8 Qh7 Qxc8 Kg6 Qe6")
             and then G.Status = Stalemate, "Loyd's 10-move stalemate, Rah6 and Qxd7+");
      New_Game (G, 7, 600_000);
      Check (Play_Line (G, "a4 b5 axb5 a6 bxa6 Bb7 axb7 Nc6 bxa8=Q Nf6 Qxd8+ Kxd8"),
             "SAN: promotion bxa8=Q, Qxd8+");
      New_Game (G, 7, 600_000);
      Check (Play_Line (G, "e4 Nf6 e5 d5 exd6 Nc6 d7+ Kxd7 Nf3 e5 Be2 Bd6 O-O"),
             "SAN: en passant exd6, d7+, castling O-O");
      Navigate (G, To_Start);
      Check (G.View_Ply = 0 and then G.View = G.Start, "nav to start");
      Navigate (G, Forward);
      Navigate (G, Forward);
      Check (G.View_Ply = 2 and then not G.Running, "nav forward, game paused");
      Navigate (G, Back);
      Check (G.View_Ply = 1, "nav back");
      Navigate (G, To_End);
      Check (G.View = G.Current, "nav to end");
      --  Human clicks: e2 then e4.
      New_Game (G, 7, 600_000);
      Set_Auto (G, White, False);
      Click (G, 16#14#, Changed);
      Check (G.Selected = 16#14# and then Is_Target (G, 16#34#)
             and then not Is_Target (G, 16#44#), "click selects e2, e4 is a target");
      Click (G, 16#34#, Changed);
      Check (G.Plies = 1 and then SAN_Of (G, 1) = "e4" and then G.Running,
             "click e4 plays the move and starts the clock");
      --  Auto: random moves every 500 ms, the same for the same seed.
      for Run in 1 .. 2 loop
         New_Game (G, 12345, 15_000);
         G.External := False;
         G.Fixed_Nodes := 1;             --  1-node budget: depth 2 only, instant
         Toggle_Run (G);
         for K in 1 .. 20 loop
            Tick (G, 250, Changed);
         end loop;
         if Run = 1 then
            Len := 0;
            for N in 1 .. G.Plies loop
               First_Line (Len + 1 .. Len + G.SANs (N).Len) := SAN_Of (G, N);
               Len := Len + G.SANs (N).Len;
            end loop;
         end if;
      end loop;
      declare
         Again : String (1 .. 40);
         L2    : Natural := 0;
      begin
         for N in 1 .. G.Plies loop
            Again (L2 + 1 .. L2 + G.SANs (N).Len) := SAN_Of (G, N);
            L2 := L2 + G.SANs (N).Len;
         end loop;
         Check (G.Plies = 10 and then Again (1 .. L2) = First_Line (1 .. Len)
                and then G.Clock (White) = 15_000 - 5 * 500
                and then G.Clock (Black) = 15_000 - 5 * 500,
                "Auto plays 10 plies in 5 s, same seed same moves, clocks run");
      end;
      Toggle_Run (G);
      Tick (G, 5_000, Changed);
      Check (not G.Running and then G.Plies = 10, "pause stops moves and clocks");
      G.Fixed_Nodes := 0;
      --  Fitness choices.
      declare
         Index : Positive;
         Info  : Ply_Info;
         function Chosen (Line : String) return String is
            T : SAN_Text;
         begin
            New_Game (G, 7, 600_000);
            if Line'Length > 0 and then not Play_Line (G, Line) then
               return "?";
            end if;
            Choose (G, Index, Info);
            To_SAN (G.Current, G.Legal, G.Legal.Items (Index), T);
            return T.Data (1 .. T.Len);
         end Chosen;
         First_Move : constant String := Chosen ("");
      begin
         Put_Line ("     opening choice: " & First_Move);
         Check (First_Move = "e4" or else First_Move = "d4" or else First_Move = "Nf3"
                or else First_Move = "Nc3", "fitness opens with e4, d4, Nf3 or Nc3");
         Put_Line ("     depth" & Info.Depth'Image & "," & Info.Nodes'Image & " nodes, expects "
                   & Info.Cands (1).Reply.Data (1 .. Info.Cands (1).Reply.Len));
         Check (Info.Auto and then Info.N_Cands = Max_Cands and then Info.Depth >= 3
                and then Info.Cands (1).Score = Info.Score and then Info.Cands (1).Reply.Len > 0
                and then Info.Cands (2).Score <= Info.Score and then Info.Cands (3).Score <= Info.Cands (2).Score,
                "search: depth 3+, three ranked candidates with expected replies");
         Check (Chosen ("e4 Nf6 Nc3 Ng4") = "Qxg4", "fitness takes a free knight (Qxg4)");
         --  Robert's v0.3 game (seed 1650314016): 5.Ne5? dropped d4, 8...e3? allowed Nxc7+.
         declare
            M5 : constant String := Chosen ("Nf3 Nc6 Nc3 Nf6 d4 d5 e4 dxe4");
         begin
            Put_Line ("     before 5.Ne5: " & M5 & " (expects " & Info.Cands (1).Reply.Data (1 .. Info.Cands (1).Reply.Len)
                      & ", score" & Info.Score'Image & ", depth" & Info.Depth'Image & ")");
            Check (M5 /= "Ne5" and then M5 /= "Ng5" and then M5 /= "Nh4" and then M5 /= "Nd2"
                   and then M5 /= "Ng1" and then M5 /= "?", "Robert's game: no 5.Ne5 (keeps d4 defended)");
         end;
         declare
            M8 : constant String := Chosen ("Nf3 Nc6 Nc3 Nf6 d4 d5 e4 dxe4 Ne5 Qxd4 Qxd4 Nxd4 Bb5+ Nxb5 Nxb5");
         begin
            Put_Line ("     before 8...e3: " & M8 & " (expects " & Info.Cands (1).Reply.Data (1 .. Info.Cands (1).Reply.Len)
                      & ", score" & Info.Score'Image & ", depth" & Info.Depth'Image & ")");
            Check (M8 /= "e3" and then M8 /= "?", "Robert's game: no 8...e3 (meets the Nxc7+ fork)");
         end;
         Check (Chosen ("f3 e5 g4") = "Qh4#", "always plays mate in one (Qh4#)");
         New_Game (G, 7, 600_000);
         Check (G.W (White) /= G.W (Black)
                and then (for all T in Term =>
                            abs (G.W (White) (T) - Default_Weights (T)) <= abs Default_Weights (T) / 20 + 1),
                "seeded jitter: White and Black weights differ, within 5 %");
      end;
      --  Draw rules.
      New_Game (G, 7, 600_000);
      Check (Play_Line (G, "Nf3 Nf6 Ng1 Ng8") and then not Can_Claim (G)
             and then Play_Line (G, "Nf3 Nf6 Ng1 Ng8") and then Can_Claim (G),
             "threefold repetition becomes claimable");
      Claim_Draw (G);
      Check (G.Status = Draw_Threefold and then Result_Of (G.Status) = Drawn, "threefold claimed: draw");
      New_Game (G, 7, 600_000);
      Check (Play_Line (G, "Nf3 Nf6 Ng1 Ng8 Nf3 Nf6 Ng1 Ng8 Nf3 Nf6 Ng1 Ng8 Nf3 Nf6 Ng1 Ng8")
             and then G.Status = Draw_Fivefold, "fivefold repetition ends the game");
      New_Game (G, 7, 600_000);
      G.Current.Halfmove := 99;
      Check (Play_Line (G, "Nf3") and then Can_Claim (G), "50-move rule claimable");
      Claim_Draw (G);
      Check (G.Status = Draw_Fifty, "50-move rule claimed: draw");
      New_Game (G, 7, 600_000);
      G.Current.Halfmove := 149;
      Check (Play_Line (G, "Nf3") and then G.Status = Draw_Seventy_Five, "75-move rule ends the game");
      declare
         function Dead (FEN : String) return Boolean is
            Q : Position;
            S : FEN_Status;
         begin
            Set_FEN (FEN, Q, S);
            return S = OK and then Chess.Rules.Insufficient_Material (Q);
         end Dead;
         function Mates (FEN : String; C : Color) return Boolean is
            Q : Position;
            S : FEN_Status;
         begin
            Set_FEN (FEN, Q, S);
            return S = OK and then Chess.Rules.Can_Mate (Q, C);
         end Mates;
      begin
         Check (Dead ("8/8/8/4k3/8/8/8/4K3 w - - 0 1") and then Dead ("8/8/8/4k3/8/8/8/4KN2 w - - 0 1")
                and then Dead ("8/8/8/4k3/5b2/8/8/2B1K3 w - - 0 1")
                and then not Dead ("8/8/8/4kb2/8/8/8/2B1K3 w - - 0 1")
                and then not Dead ("8/8/8/4k3/8/8/4P3/4K3 w - - 0 1"),
                "dead positions: K-K, KN-K, KB-KB same colour; not opposite bishops or a pawn");
         Check (Mates ("8/8/8/4k3/8/8/8/R3K3 w - - 0 1", White)
                and then not Mates ("8/8/8/4k3/8/8/8/R3K3 w - - 0 1", Black)
                and then not Mates ("8/8/8/4k3/8/8/8/N3K3 w - - 0 1", White)
                and then Mates ("8/8/4p3/4k3/8/8/8/N3K3 w - - 0 1", White),
                "flag fall: who can still mate");
      end;
      --  Promotion choice for a human.
      New_Game (G, 7, 600_000);
      Check (Play_Line (G, "a4 b5 axb5 a6 bxa6 Bb7 axb7 Nc6"), "line to a promotion");
      Set_Auto (G, White, False);
      Click (G, 16#61#, Changed);
      Click (G, 16#70#, Changed);
      Check (G.Promo_To = 16#70# and then G.Plies = 8, "promotion waits for a choice");
      Promote (G, Knight, Changed);
      Check (G.Plies = 9 and then SAN_Of (G, 9) = "bxa8=N", "under-promotion bxa8=N by choice");
      --  Flag fall.
      New_Game (G, 1, 1_000);
      Set_Auto (G, White, False);
      Toggle_Run (G);
      Tick (G, 1_500, Changed);
      Check (G.Status = White_Flag_Fall and then G.Clock (White) = 0 and then Changed
             and then Result_Of (G.Status) = Black_Wins, "flag fall: White loses on time");

      --  v0.7 resignation. Black (Auto) is a queen and a rook down; White
      --  (human here) walks its rook up the e-file, so no position repeats.
      declare
         procedure Load (FEN : String) is
            P  : Position;
            St : FEN_Status;
         begin
            Set_FEN (FEN, P, St);
            G.Start := P;
            G.Current := P;
            G.View := P;
            G.Keys (0) := P.Key;
            Generate_Legal (P, G.Legal);
         end Load;

         Lost : constant String := "k7/ppp5/8/8/8/8/5PPP/3QR1K1 b - - 0 1";
         Rook : constant array (1 .. 6) of Square :=
           [16#04#, 16#14#, 16#24#, 16#34#, 16#44#, 16#54#];

         --  Plays until Black has had Black_Moves turns or the game ended.
         procedure Run (Black_Moves : Positive) is
            Turns : Natural := 0;
            Before : Natural;
            I : Move_Count;
         begin
            Toggle_Run (G);
            while G.Status = Ongoing and then Turns < Black_Moves loop
               if G.Current.Side = Black then
                  Turns := Turns + 1;
                  Before := G.Plies;
                  for K in 1 .. 200 loop
                     Tick (G, 600, Changed);
                     exit when G.Plies /= Before or else G.Status /= Ongoing;
                  end loop;
               else
                  I := Find (G.Legal, Rook (G.Plies / 2 + 1), Rook (G.Plies / 2 + 2), Empty);
                  exit when I = 0;
                  Play (G, I);
               end if;
            end loop;
         end Run;

         function All_Bad return Boolean is
           (for all K in 1 .. Resign_Moves => G.Resign_Scores (K) <= Resign_Score);
      begin
         New_Game (G, 3, 600_000);
         G.External := False;
         G.Fixed_Nodes := 20_000;
         Set_Auto (G, White, False);
         Load (Lost);
         Run (10);
         Put_Line ("     resign: status " & G.Status'Image & " after" & G.Plies'Image & " plies, scores"
                   & G.Resign_Scores (1)'Image & G.Resign_Scores (2)'Image & G.Resign_Scores (3)'Image
                   & G.Resign_Scores (4)'Image & G.Resign_Scores (5)'Image);
         Check (G.Status = Black_Resigns and then Result_Of (G.Status) = White_Wins
                and then G.Plies = 8 and then G.Resign_Auto and then G.Resign_N = Resign_Moves
                and then All_Bad and then not G.Running,
                "resign: Auto Black resigns on its 5th search <= -700 (4 moves played)");

         New_Game (G, 3, 600_000);
         G.External := False;
         G.Fixed_Nodes := 20_000;
         Set_Auto (G, White, False);
         Set_Auto_Resign (G, False);
         Load (Lost);
         Run (6);
         Check (G.Status = Ongoing and then G.Plies >= 11 and then G.Bad_Run (Black) = Resign_Moves,
                "resign: Auto resigns off, Black keeps playing (6 bad moves)");

         --  Opponent without mating material: never resign, even after a
         --  full run of bad scores.
         New_Game (G, 3, 600_000);
         Load ("8/8/8/8/8/2k5/2p5/K7 b - - 0 1");
         G.Bad_Run (Black) := Resign_Moves;
         Check (not Should_Resign (G, Black), "resign: never when the opponent has a bare king");
         Load ("8/8/8/8/8/2k5/2p5/K6R b - - 0 1");
         Check (Should_Resign (G, Black), "resign: same run with a white rook does resign");
         Load ("8/8/8/8/8/2k5/8/K5N1 b - - 0 1");
         Check (not Should_Resign (G, Black), "resign: never against a lone knight (bare king side)");

         --  Human resignation: the only human side, or the side to move.
         New_Game (G, 3, 600_000);
         Check (Human_Resign_Side (G) = -1, "resign: no human side, no resign button");
         Set_Auto (G, Black, False);
         Check (Human_Resign_Side (G) = 1, "resign: human Black may resign");
         Resign_Human (G);
         Check (G.Status = Black_Resigns and then not G.Resign_Auto and then G.Resign_N = 0
                and then Result_Of (G.Status) = White_Wins and then Human_Resign_Side (G) = -1,
                "resign: human Black resigns, 1-0");
         New_Game (G, 3, 600_000);
         Set_Auto (G, White, False);
         Set_Auto (G, Black, False);
         Check (Human_Resign_Side (G) = 0, "resign: two humans, side to move (White) may resign");
      end;
   end;

   --  Transposition table: same best score and an equally good best move
   --  as the search without it, at a fixed depth.
   declare
      type Search_Access is access Chess.Search.Search_State;
      type Keys_Access is access Chess.Search.Key_History;
      S    : constant Search_Access := new Chess.Search.Search_State;
      Keys : constant Keys_Access := new Chess.Search.Key_History;

      procedure Fixed (FEN : String; Depth : Positive; TT : Boolean;
                       Best : out Natural; Score : out Integer; Ties : out Natural;
                       Pruning : Boolean := False) is
         P  : Position;
         St : FEN_Status;
         L  : Move_List;
         R  : Chess.Search.Ranked;
         N  : Natural;
      begin
         Set_FEN (FEN, P, St);
         Generate_Legal (P, L);
         Keys (0) := P.Key;
         Chess.Search.Start (S.all, P, L, Default_Weights, 0, Natural'Last / 4,
                             Use_TT => TT, Depth_Limit => Depth, Pruning => Pruning);
         Chess.Search.Set_Limits (S.all, Natural'Last / 4, Natural'Last, Natural'Last);
         while not S.Done loop
            Chess.Search.Step (S.all, Keys.all, Natural'Last / 4);
         end loop;
         Chess.Search.Ranking (S.all, R, N);
         Best := R (1);
         Score := S.Best_Scores (R (1));
         Ties := 1;
         while Ties < N and then S.Best_Scores (R (Ties + 1)) = Score loop
            Ties := Ties + 1;
         end loop;
      end Fixed;

      type Case_Rec is record
         FEN   : access constant String;
         Depth : Positive;
      end record;
      F1 : aliased constant String := "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";
      F2 : aliased constant String := "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1";
      F3 : aliased constant String := "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1";
      F4 : aliased constant String := "r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7";
      F5 : aliased constant String := "r1b1kb1r/ppp2ppp/5n2/1N6/8/4p3/PPP2PPP/R1B1K2R b KQkq - 0 8";
      Cases : constant array (1 .. 5) of Case_Rec :=
        [(F1'Access, 4), (F2'Access, 3), (F3'Access, 5), (F4'Access, 4), (F5'Access, 4)];
      All_Same : Boolean := True;
   begin
      for C of Cases loop
         declare
            B1, B2, T1, T2 : Natural;
            V1, V2 : Integer;
            N1, H2 : Natural;
         begin
            Fixed (C.FEN.all, C.Depth, False, B1, V1, T1);
            N1 := S.Nodes;
            Fixed (C.FEN.all, C.Depth, True, B2, V2, T2);
            H2 := S.TT_Hits;
            Put_Line ("     TT depth" & C.Depth'Image & ": score" & V1'Image & " /" & V2'Image
                      & ", nodes" & N1'Image & " ->" & S.Nodes'Image & ", hits" & H2'Image);
            --  Same score; the TT's move is one of the no-TT best moves.
            All_Same := All_Same and then V1 = V2;
            Fixed (C.FEN.all, C.Depth, False, B1, V1, T1);
            declare
               R  : Chess.Search.Ranked;
               N  : Natural;
               Ok : Boolean := False;
            begin
               Chess.Search.Ranking (S.all, R, N);
               for K in 1 .. T1 loop
                  Ok := Ok or else R (K) = B2;
               end loop;
               All_Same := All_Same and then Ok;
            end;
         end;
      end loop;
      Check (All_Same, "TT: same best score and move as without TT (5 positions, fixed depth)");

      --  v0.6 pruning (null move, PVS, late-move reductions): fewer nodes,
      --  the same best move on these positions (a quiet middlegame may pick
      --  a move scored within 5), mate distance exact.
      declare
         M2 : aliased constant String := "k7/8/2K5/8/8/8/8/7R w - - 0 1";   --  1.Kb6 Kb8 2.Rh8#
         Same_Best : Natural := 0;
         Fewer : Boolean := True;
         B1, B2, T1, T2 : Natural;
         V1, V2 : Integer;
         N1 : Natural;
      begin
         for C of Cases loop
            Fixed (C.FEN.all, C.Depth + 1, True, B1, V1, T1);
            N1 := S.Nodes;
            declare
               R  : Chess.Search.Ranked;
               N  : Natural;
            begin
               Chess.Search.Ranking (S.all, R, N);
               Fixed (C.FEN.all, C.Depth + 1, True, B2, V2, T2, Pruning => True);
               Put_Line ("     pruning depth" & Natural'Image (C.Depth + 1) & ": score" & V1'Image
                         & " /" & V2'Image & ", nodes" & N1'Image & " ->" & S.Nodes'Image
                         & ", null cuts" & S.Null_Cuts'Image);
               if (for some K in 1 .. T1 => R (K) = B2) or else abs (V1 - V2) <= 5 then
                  Same_Best := Same_Best + 1;
               end if;
               Fewer := Fewer and then S.Nodes <= N1;
            end;
         end loop;
         Check (Same_Best = Cases'Length and then Fewer,
                "pruning: same best move as full width (or within 5), fewer nodes (5 positions)");
         Fixed (M2, 5, True, B1, V1, T1);
         Fixed (M2, 5, True, B2, V2, T2, Pruning => True);
         Put_Line ("     mate in 2: score" & V1'Image & " /" & V2'Image);
         Check (V1 = Chess.Search.Mate_Value - 3 and then V2 = V1 and then B1 = B2,
                "pruning: mate in 2 found with exact distance (rook vs bare king)");
      end;

      --  v0.8: endgame flag, and progress pressure: White (a rook against a
      --  knight) must not walk into a repetition, which now scores as a
      --  loss of the Draw weight for the side ahead.
      declare
         P  : Position;
         St : FEN_Status;
         L  : Move_List;
         U  : Undo_Info;
         R  : Chess.Search.Ranked;
         N  : Natural;
         Line : constant array (1 .. 4) of Move :=
           [(From => 16#00#, To => 16#10#, Kind => Quiet, Promo => Empty),     --  Ra2
            (From => 16#43#, To => 16#53#, Kind => Quiet, Promo => Empty),     --  Kd6
            (From => 16#10#, To => 16#00#, Kind => Quiet, Promo => Empty),     --  Ra1
            (From => 16#53#, To => 16#43#, Kind => Quiet, Promo => Empty)];    --  Kd5
         Ra2 : Natural := 0;
         Endgame_Ok : Boolean;
      begin
         Set_FEN (Start_FEN, P, St);
         Generate_Legal (P, L);
         Keys (0) := P.Key;
         Chess.Search.Start (S.all, P, L, Default_Weights, 0, 1_000, Depth_Limit => 2);
         Endgame_Ok := not S.Endgame and then not S.Has_Ahead;
         Set_FEN ("8/8/8/3k4/8/4n3/8/R3K3 w - - 0 1", P, St);
         Keys (0) := P.Key;
         for K in Line'Range loop
            Make_Move (P, Line (K), U);
            Keys (K) := P.Key;
         end loop;
         Generate_Legal (P, L);
         for I in 1 .. L.Count loop
            if L.Items (I).From = 16#00# and then L.Items (I).To = 16#10# then
               Ra2 := I;
            end if;
         end loop;
         Chess.Search.Start (S.all, P, L, Default_Weights, 4, Natural'Last / 4, Depth_Limit => 4);
         Endgame_Ok := Endgame_Ok and then S.Endgame and then S.Has_Ahead and then S.Ahead = White;
         Chess.Search.Set_Limits (S.all, Natural'Last / 4, Natural'Last, Natural'Last);
         while not S.Done loop
            Chess.Search.Step (S.all, Keys.all, Natural'Last / 4);
         end loop;
         Chess.Search.Ranking (S.all, R, N);
         Put_Line ("     contempt: Ra2 (repeats) scores" & S.Best_Scores (Ra2)'Image
                   & ", best scores" & S.Best_Scores (R (1))'Image);
         Check (Endgame_Ok, "endgame flag and side ahead from root material (start: neither; R v N: both, White)");
         Check (Ra2 > 0 and then R (1) /= Ra2
                and then S.Best_Scores (Ra2) <= -(Default_Weights (Draw) / 100),
                "progress: the side ahead scores a repetition as -Draw weight and avoids it");
      end;

      --  v0.9: every way a game ends hands the end to the host exactly
      --  once (the page writes both side files then); New_Game re-arms it.
      declare
         type Game_Access is access Game_State;
         G4P : constant Game_Access := new Game_State;
         G4  : Game_State renames G4P.all;
         Ok  : Boolean := True;
         Changed : Boolean;
         Kinds : Natural := 0;

         procedure Load (FEN : String) is
            Pz : Position;
         begin
            New_Game (G4, 11, 600_000);
            Set_Auto (G4, White, False);
            Set_Auto (G4, Black, False);
            if FEN /= "" then
               Set_FEN (FEN, Pz, St);
               G4.Start := Pz;
               G4.Current := Pz;
               G4.View := Pz;
               G4.Keys (0) := Pz.Key;
               G4.Turn_Clock := G4.Clock (Pz.Side);
               Generate_Legal (Pz, G4.Legal);
            end if;
         end Load;

         procedure Move (From, To : Square) is
         begin
            Play (G4, Find (G4.Legal, From, To, Empty));
         end Move;

         procedure Expect_End (Want : Status_Kind) is
            D1, D2 : Boolean;
         begin
            Take_End (G4, D1);
            Take_End (G4, D2);
            if G4.Status = Want and then D1 and then not D2 then
               Kinds := Kinds + 1;
            else
               Put_Line ("     end hand-over failed for " & Want'Image & ": status "
                         & G4.Status'Image & D1'Image & D2'Image);
               Ok := False;
            end if;
         end Expect_End;

         procedure Not_Yet is
            D : Boolean;
         begin
            Take_End (G4, D);
            Ok := Ok and then not D;
         end Not_Yet;
      begin
         Load ("");                                       --  fool's mate
         Ok := Play_Line (G4, "f3 e5 g4");
         Not_Yet;
         Ok := Ok and then Play_Line (G4, "Qh4#");
         Expect_End (Black_Mates);
         Load ("7k/8/6K1/5Q2/8/8/8/8 w - - 0 1");          --  Qf7 stalemate
         Move (16#45#, 16#65#);
         Expect_End (Stalemate);
         Load ("");                                       --  threefold, claimed
         Ok := Ok and then Play_Line (G4, "Nf3 Nf6 Ng1 Ng8 Nf3 Nf6 Ng1 Ng8");
         Not_Yet;
         Claim_Draw (G4);
         Expect_End (Draw_Threefold);
         Load ("4k3/r7/8/8/8/8/7R/4K3 w - - 99 80");       --  fifty moves, claimed
         Move (16#04#, 16#03#);
         Claim_Draw (G4);
         Expect_End (Draw_Fifty);
         Load ("1R6/2K5/8/8/8/8/8/1r2k3 b - - 0 148");    --  148...Rxb8 149.Kxb8
         Move (16#01#, 16#71#);
         Not_Yet;
         Move (16#62#, 16#71#);
         Expect_End (Draw_Dead_Position);
         Load ("");                                       --  fivefold (automatic)
         Ok := Ok and then Play_Line (G4, "Nf3 Nf6 Ng1 Ng8 Nf3 Nf6 Ng1 Ng8 Nf3 Nf6 Ng1 Ng8 Nf3 Nf6 Ng1 Ng8");
         Expect_End (Draw_Fivefold);
         Load ("");                                       --  human resigns
         Resign_Human (G4);
         Expect_End (White_Resigns);
         New_Game (G4, 1, 1_000);                         --  flag fall
         Set_Auto (G4, White, False);
         Toggle_Run (G4);
         Tick (G4, 1_500, Changed);
         Expect_End (White_Flag_Fall);
         New_Game (G4, 1, 1_000);
         Not_Yet;
         Put_Line ("     game ends handed over once:" & Kinds'Image & " of 8 kinds");
         Check (Ok and then Kinds = 8,
                "game end: mate, stalemate, threefold, fifty, dead position, fivefold, resign, flag each hand over once");
      end;

      --  v0.9 terms: Mop_Up and Develop_Order (position after Us moved).
      declare
         function Term_Of (FEN : String; T : Term) return Integer is
            P  : Position;
            St : FEN_Status;
            L  : Move_List;
            V  : Term_Values;
            Sc : Integer;
            Us : Color;
         begin
            Set_FEN (FEN, P, St);
            Generate_Legal (P, L);
            Us := Opponent (P.Side);
            Evaluate (P, (Us => Us, Moved_Kind => King, Was_Capture => False, Was_Promotion => False,
                          Own_Move_No => (if Us = White then P.Fullmove else Integer'Max (1, P.Fullmove - 1)),
                          Replies => L.Count, King_Replies => 0,
                          Gives_Check => In_Check (P, P.Side), Repetitions => 1),
                      Default_Weights, V, Sc);
            return V (T);
         end Term_Of;
         Edge   : constant Integer := Term_Of ("k7/8/2K5/8/8/8/8/R7 b - - 0 60", Mop_Up);
         Centre : constant Integer := Term_Of ("8/8/8/3k4/8/8/8/R3K3 b - - 0 60", Mop_Up);
         Level  : constant Integer := Term_Of ("k7/8/2K5/8/8/8/8/R6r b - - 0 60", Mop_Up);
         Behind : constant Integer := Term_Of ("k7/8/2K5/8/8/8/8/R7 w - - 0 60", Mop_Up);
         K_Walk : constant Integer := Term_Of ("rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPPKPPP/RNBQ1BNR b kq - 1 2", Develop_Order);
         N_Out  : constant Integer := Term_Of ("rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2", Develop_Order);
         Q_Out  : constant Integer := Term_Of ("rnbqkbnr/pppp1ppp/8/4p2Q/4P3/8/PPPP1PPP/RNB1KBNR b KQkq - 1 2", Develop_Order);
         Kf8    : constant Integer := Term_Of ("rnbq1bnr/pppp1kpp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQ - 2 3", Develop_Order);
         Castled : constant Integer := Term_Of ("r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQ1RK1 b kq - 5 4", Develop_Order);
         Kf1    : constant Integer := Term_Of ("r2q1rk1/pp2bppp/2n1bn2/3p4/3P4/2NB1N2/PP3PPP/R1BQ1K1R b - - 3 22", Develop_Order);
         End_K  : constant Integer := Term_Of ("8/5k2/8/8/8/4K3/8/R7 b - - 0 60", Develop_Order);
      begin
         Put_Line ("     mop-up: corner" & Edge'Image & ", centre" & Centre'Image & ", R v R" & Level'Image
                   & ", behind" & Behind'Image);
         Put_Line ("     develop order: 2.Ke2" & K_Walk'Image & ", 2.Nf3" & N_Out'Image & ", 2.Qh5" & Q_Out'Image
                   & ", 2...Kf7 (Black's view)" & Kf8'Image & ", O-O" & Castled'Image
                   & ", 22.Kf1" & Kf1'Image & ", endgame Ke3" & End_K'Image);
         Check (Edge > Centre and then Centre > 0 and then Level = 0 and then Behind < 0,
                "terms: Mop_Up drives the lone king to the edge, own king near; 0 when level");
         Check (K_Walk = -Default_Weights (Develop_Order) / 100 and then N_Out = 0
                and then Q_Out = -Default_Weights (Develop_Order) / 100
                and then Kf8 = -Default_Weights (Develop_Order) / 100 and then Castled = 0
                and then Kf1 = -Default_Weights (Develop_Order) / 100 and then End_K = 0,
                "terms: Develop_Order penalises an early king walk like an early queen/rook move");
      end;

      --  v0.10 terms: Progress, Passed_Pawn, King_Centre (after Us moved).
      declare
         function Term_Of (FEN : String; T : Term) return Integer is
            P  : Position;
            St : FEN_Status;
            L  : Move_List;
            V  : Term_Values;
            Sc : Integer;
            Us : Color;
         begin
            Set_FEN (FEN, P, St);
            Generate_Legal (P, L);
            Us := Opponent (P.Side);
            Evaluate (P, (Us => Us, Moved_Kind => Bishop, Was_Capture => False, Was_Promotion => False,
                          Own_Move_No => (if Us = White then P.Fullmove else Integer'Max (1, P.Fullmove - 1)),
                          Replies => L.Count, King_Replies => 0,
                          Gives_Check => In_Check (P, P.Side), Repetitions => 1),
                      Default_Weights, V, Sc);
            return V (T);
         end Term_Of;
         --  Black a bishop up (Black just moved), fifty-move clock 0 / 56 / 100.
         Pr0   : constant Integer := Term_Of ("8/5k2/3b4/8/8/2B5/8/5K2 w - - 0 70", Progress);
         Pr56  : constant Integer := Term_Of ("8/5k2/3bb3/8/8/2B5/8/5K2 w - - 56 70", Progress);
         Pr100 : constant Integer := Term_Of ("8/5k2/3bb3/8/8/2B5/8/5K2 w - - 99 90", Progress);
         PrLvl : constant Integer := Term_Of ("8/5k2/3b4/8/8/2B5/8/5K2 w - - 56 70", Progress);
         PrBeh : constant Integer := Term_Of ("8/5k2/3bb3/8/8/2B5/8/5K2 b - - 56 70", Progress);
         --  87.cxd6: White's passed d-pawn on the 6th, Black's king far / near.
         Pd_Far  : constant Integer := Term_Of ("8/7k/3P4/8/8/8/5K2/8 b - - 0 87", Passed_Pawn);
         Pd_Near : constant Integer := Term_Of ("8/3k4/3P4/8/8/8/5K2/8 b - - 0 87", Passed_Pawn);
         Pd_7th  : constant Integer := Term_Of ("8/3P2k1/8/8/8/8/5K2/8 b - - 0 90", Passed_Pawn);
         Pd_5th  : constant Integer := Term_Of ("8/6k1/8/3P4/8/8/5K2/8 b - - 0 87", Passed_Pawn);
         Pd_Stop : constant Integer := Term_Of ("8/3p2k1/3P4/8/8/8/5K2/8 b - - 0 87", Passed_Pawn);
         --  Black's 2...g5 / king on e8 at move 14 with queens on / castled.
         Kc_G5   : constant Integer := Term_Of ("rnbqkbnr/pppppp1p/8/6p1/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2", King_Centre);
         Kc_Mid  : constant Integer := Term_Of ("r1bqk2r/ppp2ppp/2n2n2/3pp3/1b1PP3/2N2N2/PPP2PPP/R1BQKB1R w KQkq - 0 14", King_Centre);
         Kc_Cast : constant Integer := Term_Of ("r1bq1rk1/ppp2ppp/2n2n2/3pp3/1b1PP3/2N2N2/PPP2PPP/R1BQKB1R w KQ - 0 14", King_Centre);
         Kc_NoQ  : constant Integer := Term_Of ("r1b1k2r/ppp2ppp/2n2n2/3pp3/1b1PP3/2N2N2/PPP2PPP/R1B1KB1R w KQkq - 0 14", King_Centre);
         U       : constant Integer := Default_Weights (Passed_Pawn) / 100;
      begin
         Put_Line ("     progress (Black a bishop up): clock 0" & Pr0'Image & ", 56" & Pr56'Image & ", 99" & Pr100'Image
                   & ", level" & PrLvl'Image & ", White's view" & PrBeh'Image);
         Put_Line ("     passed pawn: d6 king far" & Pd_Far'Image & ", king near" & Pd_Near'Image & ", d7" & Pd_7th'Image
                   & ", d5" & Pd_5th'Image & ", blocked by d7 pawn" & Pd_Stop'Image);
         Put_Line ("     king centre: 2...g5" & Kc_G5'Image & ", both on e-file at move 14" & Kc_Mid'Image
                   & ", Black castled (White's e1 counts)" & Kc_Cast'Image & ", queens off" & Kc_NoQ'Image);
         Check (Pr0 = 0 and then Pr56 = -56 * Default_Weights (Progress) / 100
                and then Pr100 = -99 * Default_Weights (Progress) / 100 and then PrLvl = 0 and then PrBeh = -Pr56,
                "terms: Progress costs the side ahead up to 50 cp as the fifty-move clock runs");
         --  White (Us, just moved) owns the pawn; Black to move.
         Check (Pd_Far = 3 * U and then Pd_Near = U and then Pd_7th > Pd_Near and then Pd_5th = 0
                and then Pd_Stop = 0,
                "terms: Passed_Pawn on the 6th/7th, more outside the king's square");
         Check (Kc_G5 = -Default_Weights (King_Centre) / 100 and then Kc_Mid = 0
                and then Kc_Cast = Default_Weights (King_Centre) / 100 and then Kc_NoQ = 0,
                "terms: King_Centre for pawn storms before castling and a central king with queens on");
      end;

      --  v0.10 time: a simplified endgame with more than 60 s left doubles
      --  the allocation (still <= 5 % of the clock).
      declare
         type Game_Access is access Game_State;
         G5P : constant Game_Access := new Game_State;
         G5 : Game_State renames G5P.all;
         Pz : Position;
         T_Mid, T_End : Natural;
      begin
         New_Game (G5, 5, 600_000);
         G5.Current.Fullmove := 60;
         G5.Clock (White) := 200_000;
         T_Mid := Think_Target_Ms (G5);
         Set_FEN ("8/5k2/3b4/8/8/2B5/8/5K2 w - - 0 60", Pz, St);
         G5.Current := Pz;
         G5.Clock (White) := 200_000;
         T_End := Think_Target_Ms (G5);
         G5.Clock (White) := 59_000;
         Put_Line ("     time: move 60, 200 s: middlegame" & T_Mid'Image & " ms, endgame" & T_End'Image
                   & " ms; endgame at 59 s" & Think_Target_Ms (G5)'Image & " ms");
         Check (T_End = 2 * T_Mid and then T_End <= 10_000
                and then Think_Target_Ms (G5) = (59_000 - Reserve_Ms) / 44,
                "time: simplified endgame with > 60 s left thinks twice as long, 5 % cap kept");
      end;

      --  v0.9 time use: target <= 5 % of the clock, hard stop <= 5 %, at
      --  least 40 moves assumed left (60 at the start, 3/4 of the moves
      --  played in long games), a 1 s floor while the clock covers 30 of
      --  them, pacing shrinks inside the reserve; Debug thinks 100 ms.
      declare
         type Game_Access is access Game_State;
         G2P : constant Game_Access := new Game_State;
         G2 : Game_State renames G2P.all;
         Ok : Boolean := True;
         Left : Natural;
      begin
         New_Game (G2, 5, 600_000);
         Ok := Think_Target_Ms (G2) = 590_000 / 60 / 2;          --  opening: half
         for Move_No in 5 .. 200 loop
            for Clock_S in 11 .. 600 loop
               if Clock_S mod 7 = 0 then
                  G2.Current.Fullmove := Move_No;
                  G2.Clock (White) := Clock_S * 1_000;
                  Left := Natural'Max (Natural'Max (40, 60 - Natural'Min (Move_No - 1, 60)),
                                       (Move_No - 1) * 3 / 4);
                  Ok := Ok and then Think_Target_Ms (G2) <= Clock_S * 1_000 / 20
                    and then Think_Hard_Ms (G2) <= Clock_S * 1_000 / 20
                    and then Think_Hard_Ms (G2) >= Think_Target_Ms (G2)
                    and then Think_Target_Ms (G2) >= (Clock_S * 1_000 - Reserve_Ms) / Left - 1
                    and then (Clock_S < 40 or else Think_Target_Ms (G2) >= 1_000);
               end if;
            end loop;
         end loop;
         G2.Current.Fullmove := 101;             --  100 moves played: 75 left
         G2.Clock (White) := 160_000;
         Ok := Ok and then Think_Target_Ms (G2) = 150_000 / 75 and then Pace_Ms (G2) = 500;
         G2.Clock (White) := 45_000;             --  floor: 35 s / 75 < 1 s
         Ok := Ok and then Think_Target_Ms (G2) = 1_000;
         G2.Clock (White) := 30_000;             --  below the floor's clock
         Ok := Ok and then Think_Target_Ms (G2) = 20_000 / 75;
         G2.Clock (White) := 8_000;
         Ok := Ok and then Think_Target_Ms (G2) = 0 and then Pace_Ms (G2) = 200;
         Put_Line ("     time: move 101, 160 s left -> target" & Natural'Image (150_000 / 75)
                   & " ms; 45 s left -> 1000 ms floor");
         Check (Ok, "time: <= 5 % per think, >= 40 moves (3/4 of played) assumed left, 1 s floor, hard >= target, pacing in the reserve");
         Set_Debug (G2, True);
         G2.Clock (White) := 590_000;
         Ok := Think_Target_Ms (G2) = Debug_Think_Ms and then Think_Hard_Ms (G2) = Debug_Think_Ms
           and then Pace_Ms (G2) = Debug_Think_Ms;
         G2.Clock (White) := 3_000;
         Ok := Ok and then Think_Target_Ms (G2) = Debug_Think_Ms and then Pace_Ms (G2) = 75;
         New_Game (G2, 5, 600_000);
         Check (Ok and then not G2.Debug and then G2.Auto_Resign,
                "debug: 100 ms think and pause whatever the clock; New_Game clears it, Auto resigns on");
      end;

      --  v0.9 draws: stalemate, repetition (the opponent may claim it),
      --  the 50-move rule and dead positions score exactly as draws: 0 with
      --  nobody ahead at the root, -Draw weight for the side ahead and
      --  +Draw weight for the other side, never material or other terms.
      declare
         C_Draw : constant Integer := Default_Weights (Draw) / 100;

         function Sq (T : String) return Square is
           (Make_Square (Character'Pos (T (T'First)) - Character'Pos ('a'),
                         Character'Pos (T (T'First + 1)) - Character'Pos ('1')));

         function Find_UCI (L : Move_List; T : String) return Natural is
         begin
            for I in 1 .. L.Count loop
               if L.Items (I).From = Sq (T (T'First .. T'First + 1))
                 and then L.Items (I).To = Sq (T (T'First + 2 .. T'First + 3))
               then
                  return I;
               end if;
            end loop;
            return 0;
         end Find_UCI;

         --  Searches FEN after Line (moves like "e1d1 d8e8") to Depth and
         --  reports the score of root move Probe and whether it is best.
         procedure Probe_Search
           (FEN, Line, Probe : String; Depth : Positive;
            Score : out Integer; Is_Best : out Boolean; Best_Score : out Integer)
         is
            P  : Position;
            St : FEN_Status;
            L  : Move_List;
            U  : Undo_Info;
            R  : Chess.Search.Ranked;
            N  : Natural;
            Plies : Natural := 0;
            K  : Natural := Line'First;
            I  : Natural;
         begin
            Score := Integer'First;
            Is_Best := False;
            Best_Score := Integer'First;
            Set_FEN (FEN, P, St);
            Keys (0) := P.Key;
            while K + 3 <= Line'Last loop
               Generate_Legal (P, L);
               I := Find_UCI (L, Line (K .. K + 3));
               if I = 0 then
                  Put_Line ("     no move " & Line (K .. K + 3));
                  return;
               end if;
               Make_Move (P, L.Items (I), U);
               Plies := Plies + 1;
               Keys (Plies) := P.Key;
               K := K + 5;
            end loop;
            Generate_Legal (P, L);
            I := Find_UCI (L, Probe);
            if I = 0 then
               Put_Line ("     no probe move " & Probe);
               return;
            end if;
            Chess.Search.Start (S.all, P, L, Default_Weights, Plies, Natural'Last / 4,
                                Depth_Limit => Depth);
            Chess.Search.Set_Limits (S.all, Natural'Last / 4, Natural'Last, Natural'Last);
            while not S.Done loop
               Chess.Search.Step (S.all, Keys.all, Natural'Last / 4);
            end loop;
            Chess.Search.Ranking (S.all, R, N);
            Score := S.Best_Scores (I);
            Is_Best := R (1) = I;
            Best_Score := S.Best_Scores (R (1));
         end Probe_Search;

         procedure Expect
           (What, FEN, Line, Probe : String; Depth : Positive; Want : Integer;
            Must_Avoid : Boolean := False)
         is
            Sc, B : Integer;
            Best  : Boolean;
         begin
            Probe_Search (FEN, Line, Probe, Depth, Sc, Best, B);
            Put_Line ("     " & What & ": " & Probe & " scores" & Sc'Image
                      & " (best" & B'Image & (if Best then ", chosen)" else ")"));
            Check (Sc = Want and then (not Must_Avoid or else not Best),
                   "draws: " & What & " scores" & Want'Image
                   & (if Must_Avoid then " and is avoided" else ""));
         end Expect;
      begin
         --  89.Re4+ Kxe4 stalemate (material about level: R+P v N+B).
         Expect ("stalemate, level", "8/8/8/8/3kR3/5n1b/5P2/7K b - - 0 1", "", "d4e4", 4, 0);
         --  The same with Black a minor ahead: the side ahead avoids it.
         Expect ("stalemate, Black ahead", "8/8/8/8/3kR3/5n1b/8/7K b - - 0 1", "", "d4e4", 4,
                 -C_Draw, Must_Avoid => True);
         --  Ke8 repeats the position a third time (White could claim).
         Expect ("threefold, level", "4k3/r7/8/8/8/8/7R/4K3 w - - 0 1",
                 "e1d1 e8d8 d1e1 d8e8 e1d1 e8d8 d1e1", "d8e8", 4, 0);
         --  Fifty-move rule: any quiet move from halfmove 99.
         Expect ("fifty-move, level", "4k3/r7/8/8/8/8/7R/4K3 w - - 99 80", "", "e1d1", 4, 0);
         --  148.Rb8 Rxb8 149.Kxb8: bare kings, level material.
         Expect ("dead position, level", "1R6/2K5/8/8/8/8/8/1r2k3 b - - 0 1", "", "b1b8", 4, 0);
         --  The same trade with Black a knight ahead: K+N v K is dead, so
         --  the side ahead must not trade into it.
         Expect ("dead position, Black ahead", "1R6/2K5/8/8/8/8/5n2/1r2k3 b - - 0 1", "", "b1b8", 4,
                 -C_Draw, Must_Avoid => True);
         --  Colours swapped: White a knight ahead must not trade either.
         Expect ("dead position, White ahead", "1r6/2k5/8/8/8/8/5N2/1R2K3 w - - 0 1", "", "b1b8", 4,
                 -C_Draw, Must_Avoid => True);
         --  Black a knight behind: repeating scores +Draw weight for it.
         Expect ("threefold, Black behind", "4k3/r7/8/8/8/8/2N4R/4K3 w - - 0 1",
                 "e1d1 e8d8 d1e1 d8e8 e1d1 e8d8 d1e1", "d8e8", 4, C_Draw);

         --  Auto claims: the side behind claims a threefold, the side
         --  ahead plays on (and does not repeat again).
         declare
            type Game_Access is access Game_State;
            G3P : constant Game_Access := new Game_State;
            G3 : Game_State renames G3P.all;
            Pz : Position;
            Changed : Boolean;
            Ok_Behind, Ok_Ahead : Boolean := True;
            procedure Setup (Plies : Natural) is
            begin
               New_Game (G3, 7, 600_000);
               Set_FEN ("8/8/8/3k4/8/4n3/8/R3K3 w - - 0 1", Pz, St);
               G3.Start := Pz;
               G3.Current := Pz;
               G3.View := Pz;
               G3.Keys (0) := Pz.Key;
               Generate_Legal (Pz, G3.Legal);
               Set_Auto (G3, White, False);
               Set_Auto (G3, Black, False);
               G3.Fixed_Nodes := 2_000;
               for K in 1 .. Plies loop
                  declare
                     From : constant Square :=
                       (case (K - 1) mod 4 is when 0 => 16#00#, when 1 => 16#43#,
                                              when 2 => 16#10#, when others => 16#53#);
                     To   : constant Square :=
                       (case (K - 1) mod 4 is when 0 => 16#10#, when 1 => 16#53#,
                                              when 2 => 16#00#, when others => 16#43#);
                  begin
                     Play (G3, Find (G3.Legal, From, To, Empty));
                  end;
               end loop;
            end Setup;
         begin
            Setup (9);              --  Black (a rook down) to move, third time
            Ok_Behind := Can_Claim (G3) and then Auto_Claims (G3);
            Set_Auto (G3, Black, True);
            Toggle_Run (G3);
            for K in 1 .. 20 loop
               Tick (G3, 600, Changed);
            end loop;
            Ok_Behind := Ok_Behind and then G3.Status = Draw_Threefold;
            Setup (8);              --  White (a rook up) to move, third time
            Ok_Ahead := Can_Claim (G3) and then not Auto_Claims (G3);
            Set_Auto (G3, White, True);
            Toggle_Run (G3);
            for K in 1 .. 20 loop
               Tick (G3, 600, Changed);
               exit when G3.Plies > 8;
            end loop;
            Ok_Ahead := Ok_Ahead and then G3.Status = Ongoing and then G3.Plies = 9
              and then SAN_Of (G3, 9) /= "Ra2";
            Put_Line ("     claims: ahead played "
                      & (if G3.Plies = 9 then SAN_Of (G3, 9) else "nothing"));
            Check (Ok_Behind and then Ok_Ahead,
                   "draws: Auto behind claims a threefold, Auto ahead plays on and does not repeat");
         end;
      end;
   end;

   --  Chess.API
   Chess.API.Init;
   Chess.API.New_Game (99, 15_000);
   Chess.API.Set_Fixed_Nodes (1);      --  depth 2 only: the first tick moves
   Check (Chess.API.Piece_At (4) = Piece'Pos (W_King)
          and then Chess.API.Piece_At (16#74#) = Piece'Pos (B_King)
          and then Chess.API.Piece_At (8) = -1
          and then Chess.API.Piece_At (999) = -1, "API piece codes");
   Check (Chess.API.Toggle_Run = 1 and then Chess.API.Tick (600) = 1
          and then Chess.API.Plies = 1 and then Chess.API.SAN (1) >= 2
          and then Chess.API.Seed = 99, "API run, tick, SAN, seed");
   Check (Chess.API.Toggle_Run = 0 and then Chess.API.Running = 0, "API pause");
   Chess.API.Navigate (0);
   Check (Chess.API.View_Ply = 0 and then Chess.API.Last_From = -1
          and then Chess.API.Legal_Count = 20, "API nav and last move");
   Chess.API.Set_Auto (0, 0);
   Check (Chess.API.Click (16#14#) = 0 and then Chess.API.Selected = -1
          and then Chess.API.Is_Target (16#34#) = 0
          and then Chess.API.In_Check = 0 and then Chess.API.King_Square (1) = 16#74#
          and then Chess.API.Status = 0 and then Chess.API.Clock (0) < 15_000,
          "API click ignored while viewing history; status and clocks");
   Chess.API.New_Game (99, 15_000);
   Check (Chess.API.Side_To_Move = 0, "API side to move");
   Check (Chess.API.Fen_Len = Start_FEN'Length, "API FEN length");
   declare
      Bytes : constant String (1 .. Start_FEN'Length)
        with Import, Address => Chess.API.Text_Ptr;
   begin
      Check (Bytes = Start_FEN, "API FEN bytes at ce_text_ptr");
   end;
   Check ((Shift_Left (Unsigned_64 (Chess.API.Hash_Hi), 32)
           or Unsigned_64 (Chess.API.Hash_Lo)) = Board_Hash (Start),
          "API hash halves");
   Check (Chess.API.Version = Chess.Version_Major * 100 + Chess.Version_Minor, "API version");
   Check (Chess.API.Term_Count = 19 and then Chess.API.Result = 0
          and then Chess.API.Can_Claim = 0 and then Chess.API.Pending_Promotion = -1,
          "API terms, result, claim, promotion");

   if Failures = 0 then
      Put_Line ("SMOKE OK");
   else
      Put_Line ("SMOKE FAILED:" & Natural'Image (Failures));
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end Smoke;
