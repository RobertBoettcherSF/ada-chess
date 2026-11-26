--  Native self-play: N seeded Auto-vs-Auto games, 50 ms per tick (as the page),
--  99-minute clocks.  Usage: selfplay [games] [first_seed] [verbose]
with Ada.Text_IO;      use Ada.Text_IO;
with Ada.Command_Line; use Ada.Command_Line;
with Ada.Calendar;     use Ada.Calendar;
with Interfaces;       use Interfaces;
with Chess.Game;       use Chess.Game;

procedure Selfplay is
   type State_Access is access Game_State;
   G       : constant State_Access := new Game_State;
   Games   : constant Positive := (if Argument_Count >= 1 then Positive'Value (Argument (1)) else 10);
   First   : constant Natural := (if Argument_Count >= 2 then Natural'Value (Argument (2)) else 1);
   Verbose : constant Boolean := Argument_Count >= 3;
   By_Status : array (Status_Kind) of Natural := [others => 0];
   By_Result : array (Result_Kind) of Natural := [others => 0];
   Total   : Natural := 0;
   Changed : Boolean;
   T0      : constant Time := Clock;
begin
   for N in 0 .. Games - 1 loop
      New_Game (G.all, Unsigned_64 (First + N), 99 * 60_000);
      Toggle_Run (G.all);
      while G.Status = Ongoing loop
         Tick (G.all, 50, Changed);
      end loop;
      By_Status (G.Status) := By_Status (G.Status) + 1;
      By_Result (Result_Of (G.Status)) := By_Result (Result_Of (G.Status)) + 1;
      Total := Total + G.Plies;
      Put ("seed" & Natural'Image (First + N) & ": " & Status_Kind'Image (G.Status)
           & "," & Natural'Image (G.Plies) & " plies");
      if Verbose then
         New_Line;
         for P in 1 .. G.Plies loop
            if P mod 2 = 1 then
               Put (Natural'Image ((P + 1) / 2) & ".");
            end if;
            Put (" " & G.SANs (P).Data (1 .. G.SANs (P).Len));
         end loop;
      end if;
      New_Line;
   end loop;
   New_Line;
   for R in Result_Kind loop
      Put_Line (Result_Kind'Image (R) & ":" & Natural'Image (By_Result (R)));
   end loop;
   for S in Status_Kind loop
      if By_Status (S) > 0 then
         Put_Line ("  " & Status_Kind'Image (S) & ":" & Natural'Image (By_Status (S)));
      end if;
   end loop;
   Put_Line ("average plies:" & Natural'Image (Total / Games)
             & "  wall" & Duration'Image (Clock - T0) & " s");
end Selfplay;
