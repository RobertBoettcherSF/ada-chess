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
      Check (Q.Has_EP and then Q.Key = Full_Key (Q), "e4 sets en passant and keeps the key");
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
         New_Game (G, 12345, 600_000);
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
                and then G.Clock (White) = 600_000 - 5 * 500
                and then G.Clock (Black) = 600_000 - 5 * 500,
                "Auto plays 10 plies in 5 s, same seed same moves, clocks run");
      end;
      Toggle_Run (G);
      Tick (G, 5_000, Changed);
      Check (not G.Running and then G.Plies = 10, "pause stops moves and clocks");
      --  Flag fall.
      New_Game (G, 1, 1_000);
      Set_Auto (G, White, False);
      Toggle_Run (G);
      Tick (G, 1_500, Changed);
      Check (G.Status = White_Flag_Fall and then G.Clock (White) = 0 and then Changed,
             "flag fall: White loses on time");
   end;

   --  Chess.API
   Chess.API.Init;
   Chess.API.New_Game (99, 600_000);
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
          and then Chess.API.Status = 0 and then Chess.API.Clock (0) < 600_000,
          "API click ignored while viewing history; status and clocks");
   Chess.API.New_Game (99, 600_000);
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
   Check (Is_Valid (Chess.API.State.Current), "API position valid");

   if Failures = 0 then
      Put_Line ("SMOKE OK");
   else
      Put_Line ("SMOKE FAILED:" & Natural'Image (Failures));
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end Smoke;
