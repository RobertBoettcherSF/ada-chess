--  Native smoke (D-027): calls every unit once with contracts on.
--  Prints SMOKE OK, or FAIL lines and exits with status 1.
with Ada.Command_Line;
with Ada.Text_IO;   use Ada.Text_IO;
with Interfaces;    use Interfaces;
with Chess;
with Chess.Types;   use Chess.Types;
with Chess.Board;   use Chess.Board;
with Chess.API;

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
   Check (Board_Hash (Start) = Board_Hash (Start_Position)
          and then Board_Hash (Start) /= 0, "board hash is stable");

   --  Chess.API
   Chess.API.Init;
   Check (Chess.API.Piece_At (4) = Piece'Pos (W_King)
          and then Chess.API.Piece_At (16#74#) = Piece'Pos (B_King)
          and then Chess.API.Piece_At (8) = -1
          and then Chess.API.Piece_At (999) = -1, "API piece codes");
   Check (Chess.API.Side_To_Move = 0, "API side to move");
   Check (Chess.API.Fen_Len = Start_FEN'Length, "API FEN length");
   declare
      Bytes : constant String (1 .. Start_FEN'Length)
        with Import, Address => Chess.API.Fen_Ptr;
   begin
      Check (Bytes = Start_FEN, "API FEN bytes at ce_fen_ptr");
   end;
   Check ((Shift_Left (Unsigned_64 (Chess.API.Hash_Hi), 32)
           or Unsigned_64 (Chess.API.Hash_Lo)) = Board_Hash (Start),
          "API hash halves");
   Check (Chess.API.Version = Chess.Version_Major * 100 + Chess.Version_Minor, "API version");
   Check (Is_Valid (Chess.API.Current), "API position valid");

   if Failures = 0 then
      Put_Line ("SMOKE OK");
   else
      Put_Line ("SMOKE FAILED:" & Natural'Image (Failures));
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end Smoke;
