package body Chess.Notation is

   procedure To_SAN
     (P : in out Position; Legal : Move_List; M : Move; Text : out SAN_Text)
   is
      procedure Put (Ch : Character) is
      begin
         pragma Assert (Text.Len < Max_SAN);
         Text.Len := Text.Len + 1;
         Text.Data (Text.Len) := Ch;
      end Put;

      function File_Char (S : Square) return Character is
        (Character'Val (Character'Pos ('a') + File_Of (S)));
      function Rank_Char (S : Square) return Character is
        (Character'Val (Character'Pos ('1') + Rank_Of (S)));

      Letter : constant array (Piece_Kind) of Character :=
        [Pawn => 'P', Knight => 'N', Bishop => 'B', Rook => 'R',
         Queen => 'Q', King => 'K'];

      Moving  : constant Real_Piece := P.Cells (M.From);
      Kind    : constant Piece_Kind := Kind_Of (Moving);
      Capture : constant Boolean := P.Cells (M.To) /= Empty or else M.Kind = En_Passant;
      U       : Undo_Info;
      Replies : Move_List;
   begin
      Text := (Data => [others => ' '], Len => 0);
      if M.Kind = Castle_King then
         Put ('O'); Put ('-'); Put ('O');
      elsif M.Kind = Castle_Queen then
         Put ('O'); Put ('-'); Put ('O'); Put ('-'); Put ('O');
      elsif Kind = Pawn then
         if Capture then
            Put (File_Char (M.From));
            Put ('x');
         end if;
         Put (File_Char (M.To));
         Put (Rank_Char (M.To));
         if M.Promo /= Empty then
            Put ('=');
            Put (Letter (Kind_Of (M.Promo)));
         end if;
      else
         Put (Letter (Kind));
         --  Disambiguation: other pieces of the same kind reaching M.To.
         declare
            Others_Any, Same_File, Same_Rank : Boolean := False;
         begin
            for I in 1 .. Legal.Count loop
               declare
                  O : constant Move := Legal.Items (I);
               begin
                  if O.To = M.To and then O.From /= M.From
                    and then P.Cells (O.From) = Moving
                  then
                     Others_Any := True;
                     Same_File := Same_File or else File_Of (O.From) = File_Of (M.From);
                     Same_Rank := Same_Rank or else Rank_Of (O.From) = Rank_Of (M.From);
                  end if;
               end;
            end loop;
            if Others_Any then
               if not Same_File then
                  Put (File_Char (M.From));
               elsif not Same_Rank then
                  Put (Rank_Char (M.From));
               else
                  Put (File_Char (M.From));
                  Put (Rank_Char (M.From));
               end if;
            end if;
         end;
         if Capture then
            Put ('x');
         end if;
         Put (File_Char (M.To));
         Put (Rank_Char (M.To));
      end if;

      Make_Move (P, M, U);
      if In_Check (P, P.Side) then
         Generate_Legal (P, Replies);
         Put ((if Replies.Count = 0 then '#' else '+'));
      end if;
      Unmake_Move (P, M, U);
   end To_SAN;

end Chess.Notation;
