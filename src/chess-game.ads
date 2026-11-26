--  One game: positions, move history with SAN, clocks, run/pause, Auto
--  sides (random legal move every Auto_Interval ms, seeded; placeholder
--  until the fitness function and search), human clicks, replay view.
--  The host only forwards elapsed time, clicks and button presses.
with Interfaces; use Interfaces;
with Chess.Types; use Chess.Types;
with Chess.Board; use Chess.Board;
with Chess.Movegen; use Chess.Movegen;
with Chess.Notation; use Chess.Notation;

package Chess.Game is

   Max_Plies     : constant := 1_024;
   Auto_Interval : constant := 500;      --  ms between Auto moves
   Max_Tick      : constant := 10_000;   --  longest elapsed time per tick
   Max_Clock     : constant := 99 * 60 * 1_000;

   subtype Ply_Count is Natural range 0 .. Max_Plies;
   subtype Clock_Ms is Natural range 0 .. Max_Clock;
   subtype Selection is Integer range -1 .. 127;

   type Status_Kind is
     (Ongoing, White_Mates, Black_Mates, Stalemate,
      White_Flag_Fall, Black_Flag_Fall, Ply_Limit);

   type Nav_Command is (To_Start, Back, Forward, To_End);

   type Move_History is array (1 .. Max_Plies) of Move;
   type SAN_History is array (1 .. Max_Plies) of SAN_Text;
   type Clocks is array (Color) of Clock_Ms;
   type Auto_Flags is array (Color) of Boolean;

   type Game_State is record
      Start    : Position;
      Current  : Position;
      View     : Position;           --  position after View_Ply plies
      Plies    : Ply_Count;
      View_Ply : Ply_Count;
      Moves    : Move_History;
      SANs     : SAN_History;
      Legal    : Move_List;          --  legal moves in Current
      Clock    : Clocks;
      Auto     : Auto_Flags;
      Running  : Boolean;
      Waited   : Natural;            --  ms since the last move
      Rng      : Unsigned_64;
      Seed     : Unsigned_64;
      Status   : Status_Kind;
      Selected : Selection;          --  square of a human's chosen piece
   end record;

   function Is_Consistent (G : Game_State) return Boolean is
     (G.View_Ply <= G.Plies and then Is_Valid (G.Current)
      and then Is_Valid (G.View));

   procedure New_Game (G : out Game_State; Seed : Unsigned_64; Base_Ms : Clock_Ms)
     with Post => Is_Consistent (G) and then G.Plies = 0
                  and then G.Status = Ongoing and then not G.Running;

   --  Play / pause. Play jumps the view to the latest position.
   procedure Toggle_Run (G : in out Game_State)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   procedure Set_Auto (G : in out Game_State; C : Color; On : Boolean);

   --  Elapsed time while the page runs. Changed is set when a move was
   --  made or the game ended.
   procedure Tick (G : in out Game_State; Ms : Natural; Changed : out Boolean)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   --  Human click on a 0x88 square: select a piece, then a target.
   procedure Click (G : in out Game_State; Sq : Square; Changed : out Boolean)
     with Pre => Is_Consistent (G) and then Is_On_Board (Sq),
          Post => Is_Consistent (G);

   function Is_Target (G : Game_State; Sq : Square) return Boolean;

   --  Replay view; viewing an earlier ply pauses the game.
   procedure Navigate (G : in out Game_State; Cmd : Nav_Command)
     with Pre => Is_Consistent (G), Post => Is_Consistent (G);

   --  Plays a legal move of Current (used by Auto and by Click).
   procedure Play (G : in out Game_State; Index : Positive)
     with Pre => Is_Consistent (G) and then Index <= G.Legal.Count
                 and then G.Status = Ongoing and then G.Plies < Max_Plies,
          Post => Is_Consistent (G) and then G.Plies = G.Plies'Old + 1;

end Chess.Game;
