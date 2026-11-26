--  Native perft runner: legal move counts against published values
--  (chessprogramming.org "Perft Results"). Exit status 1 on a mismatch.
with Ada.Calendar;     use Ada.Calendar;
with Ada.Command_Line;
with Ada.Text_IO;      use Ada.Text_IO;
with Interfaces;       use Interfaces;
with Chess.Board;      use Chess.Board;
with Chess.Movegen;    use Chess.Movegen;

procedure Perft is

   type Case_Rec is record
      Name  : access constant String;
      FEN   : access constant String;
      Depth : Natural;
      Nodes : Unsigned_64;
   end record;

   S_Start : aliased constant String := "start";
   S_Kiwi  : aliased constant String := "Kiwipete";
   S_P3    : aliased constant String := "position 3";
   S_P4    : aliased constant String := "position 4";
   S_P5    : aliased constant String := "position 5";
   S_P6    : aliased constant String := "position 6";
   F_Start : aliased constant String := Start_FEN;
   F_Kiwi  : aliased constant String :=
     "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1";
   F_P3    : aliased constant String := "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1";
   F_P4    : aliased constant String :=
     "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1";
   F_P5    : aliased constant String :=
     "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8";
   F_P6    : aliased constant String :=
     "r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10";

   Cases : constant array (Positive range <>) of Case_Rec :=
     [(S_Start'Access, F_Start'Access, 1, 20),
      (S_Start'Access, F_Start'Access, 2, 400),
      (S_Start'Access, F_Start'Access, 3, 8_902),
      (S_Start'Access, F_Start'Access, 4, 197_281),
      (S_Kiwi'Access, F_Kiwi'Access, 1, 48),
      (S_Kiwi'Access, F_Kiwi'Access, 2, 2_039),
      (S_Kiwi'Access, F_Kiwi'Access, 3, 97_862),
      (S_P3'Access, F_P3'Access, 4, 43_238),
      (S_P4'Access, F_P4'Access, 3, 9_467),
      (S_P5'Access, F_P5'Access, 3, 62_379),
      (S_P6'Access, F_P6'Access, 3, 89_890)];

   Failures : Natural := 0;
   P        : Position;
   St       : FEN_Status;
   N        : Unsigned_64;
   T0       : Time;
   Total    : Duration := 0.0;
begin
   for C of Cases loop
      Set_FEN (C.FEN.all, P, St);
      T0 := Clock;
      Perft (P, C.Depth, N);
      Total := Total + (Clock - T0);
      Put_Line ((if N = C.Nodes then "ok   " else "FAIL ") & C.Name.all & " depth"
                & C.Depth'Image & ":" & N'Image & " (expected" & C.Nodes'Image
                & ")" & Duration'Image (Clock - T0) & " s");
      if St /= OK or else N /= C.Nodes then
         Failures := Failures + 1;
      end if;
   end loop;
   --  Incremental Zobrist keys checked against Full_Key at every node.
   Set_FEN (F_Kiwi, P, St);
   Perft (P, 2, N, Check_Keys => True);
   Set_FEN (F_P4, P, St);
   Perft (P, 2, N, Check_Keys => True);
   Put_Line ("ok   Zobrist keys match Full_Key on Kiwipete and position 4 (depth 2)");
   if Failures = 0 then
      Put_Line ("PERFT OK" & Duration'Image (Total) & " s");
   else
      Put_Line ("PERFT FAILED:" & Failures'Image);
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end Perft;
