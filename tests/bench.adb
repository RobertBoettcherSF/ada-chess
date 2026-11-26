--  Native search benchmark: depth reached and nodes per second on a few
--  positions, at a fixed node budget and at a fixed wall time per move.
--  Usage: bench [nodes] [ms]   (defaults 1_000_000 nodes, 1000 ms)
with Ada.Text_IO;      use Ada.Text_IO;
with Ada.Command_Line; use Ada.Command_Line;
with Ada.Calendar;     use Ada.Calendar;
with Chess.Board;      use Chess.Board;
with Chess.Movegen;    use Chess.Movegen;
with Chess.Fitness;    use Chess.Fitness;
with Chess.Search;

procedure Bench is
   type Search_Access is access Chess.Search.Search_State;
   type Keys_Access is access Chess.Search.Key_History;
   S     : constant Search_Access := new Chess.Search.Search_State;
   Keys  : constant Keys_Access := new Chess.Search.Key_History;
   Budget : constant Natural := (if Argument_Count >= 1 then Natural'Value (Argument (1)) else 1_000_000);
   Ms     : constant Natural := (if Argument_Count >= 2 then Natural'Value (Argument (2)) else 1_000);
   type FEN_Access is access constant String;
   FENs : constant array (1 .. 8) of FEN_Access :=
     [new String'("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"),
      new String'("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"),
      new String'("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1"),
      new String'("r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7"),
      new String'("r1b1kb1r/ppp2ppp/5n2/1N6/8/4p3/PPP2PPP/R1B1K2R b KQkq - 0 8"),
      new String'("r2q1rk1/pp2bppp/2n1pn2/3p4/3P4/2NBPN2/PP3PPP/R2Q1RK1 w - - 0 10"),
      new String'("2r3k1/pp3ppp/4p3/8/3R4/1P3P2/P5PP/6K1 w - - 0 25"),
      new String'("r4rk1/1pp1qppp/p1np1n2/4p3/2B1P1b1/2NP1N2/PPP1QPPP/R4RK1 w - - 0 10")];
   Tot_Nodes, Tot_D1, Tot_D2 : Natural := 0;
   Tot_T : Duration := 0.0;
begin
   for I in FENs'Range loop
      declare
         P  : Position;
         St : FEN_Status;
         L  : Move_List;
         T0 : Time;
         D1, D2, N1 : Natural;
         E1 : Duration;
      begin
         Set_FEN (FENs (I).all, P, St);
         Generate_Legal (P, L);
         Keys (0) := P.Key;
         --  Fixed nodes (the page's ?nodes= and time-mode budget logic).
         T0 := Clock;
         Chess.Search.Start (S.all, P, L, Default_Weights, 0, Budget);
         Chess.Search.Set_Limits (S.all, Budget, 2 * Budget, Natural'Last);
         while not S.Done loop
            Chess.Search.Step (S.all, Keys.all, 20_000);
         end loop;
         E1 := Clock - T0;
         D1 := S.Best_Depth;
         N1 := S.Nodes;
         --  Fixed wall time: search until Ms have passed.
         T0 := Clock;
         Chess.Search.Start (S.all, P, L, Default_Weights, 0, Natural'Last / 4);
         Chess.Search.Set_Limits (S.all, Natural'Last / 4, Natural'Last, Natural'Last);
         while not S.Done loop
            Chess.Search.Step (S.all, Keys.all, 20_000);
            if Clock - T0 >= Duration (Ms) / 1000.0 then
               Chess.Search.Stop (S.all);
            end if;
         end loop;
         D2 := S.Best_Depth;
         Put_Line ("pos" & I'Image & ": fixed-nodes depth" & D1'Image & " nodes" & N1'Image
                   & " knps" & Natural'Image (Natural (Float (N1) / Float (E1) / 1000.0))
                   & " | fixed-time depth" & D2'Image & " nodes" & S.Nodes'Image);
         Tot_Nodes := Tot_Nodes + N1;
         Tot_T := Tot_T + E1;
         Tot_D1 := Tot_D1 + D1;
         Tot_D2 := Tot_D2 + D2;
      end;
   end loop;
   Put_Line ("mean depth fixed-nodes" & Float'Image (Float (Tot_D1) / 8.0)
             & "  fixed-time" & Float'Image (Float (Tot_D2) / 8.0)
             & "  knps" & Natural'Image (Natural (Float (Tot_Nodes) / Float (Tot_T) / 1000.0)));
end Bench;
