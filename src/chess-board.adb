package body Chess.Board is

   use type Interfaces.Unsigned_64;

   Back_Rank : constant array (File_Index) of Piece_Kind :=
     [Rook, Knight, Bishop, Queen, King, Bishop, Knight, Rook];

   --------------
   -- Is_Valid --
   --------------

   function Is_Valid (P : Position) return Boolean is
      Kings_Found : array (Color) of Natural := [0, 0];
   begin
      for S in Square loop
         if not Is_On_Board (S) then
            if P.Cells (S) /= Empty then
               return False;
            end if;
         elsif P.Cells (S) /= Empty then
            if Kind_Of (P.Cells (S)) = King then
               Kings_Found (Color_Of (P.Cells (S))) :=
                 Kings_Found (Color_Of (P.Cells (S))) + 1;
            elsif Kind_Of (P.Cells (S)) = Pawn
              and then Rank_Of (S) in 0 | 7
            then
               return False;
            end if;
         end if;
      end loop;
      for C in Color loop
         if Kings_Found (C) /= 1
           or else not Is_On_Board (P.Kings (C))
           or else P.Cells (P.Kings (C)) /= Make_Piece (C, King)
         then
            return False;
         end if;
      end loop;
      if P.Has_EP then
         if not Is_On_Board (P.EP)
           or else Rank_Of (P.EP) /= (if P.Side = White then 5 else 2)
         then
            return False;
         end if;
      end if;
      return P.Key = Full_Key (P);
   end Is_Valid;

   --------------
   -- Full_Key --
   --------------

   function Full_Key (P : Position) return Interfaces.Unsigned_64 is
      K : Interfaces.Unsigned_64 := Chess.Zobrist.Castle_Key (Mask_Of (P.Castling));
   begin
      for S in Square loop
         if Is_On_Board (S) and then P.Cells (S) /= Empty then
            K := K xor Chess.Zobrist.Piece_Key (P.Cells (S), S);
         end if;
      end loop;
      if P.Side = Black then
         K := K xor Chess.Zobrist.Side_Key;
      end if;
      if P.Has_EP and then Is_On_Board (P.EP) then
         K := K xor Chess.Zobrist.EP_Key (File_Of (P.EP));
      end if;
      return K;
   end Full_Key;

   --------------------
   -- Start_Position --
   --------------------

   function Start_Position return Position is
      P : Position :=
        (Cells    => [others => Empty],
         Side     => White,
         Castling => (others => True),
         Has_EP   => False,
         EP       => 0,
         Halfmove => 0,
         Fullmove => 1,
         Kings    => [White => Make_Square (4, 0),
                      Black => Make_Square (4, 7)],
         Key      => 0);
   begin
      for F in File_Index loop
         P.Cells (Make_Square (F, 0)) := Make_Piece (White, Back_Rank (F));
         P.Cells (Make_Square (F, 1)) := W_Pawn;
         P.Cells (Make_Square (F, 6)) := B_Pawn;
         P.Cells (Make_Square (F, 7)) := Make_Piece (Black, Back_Rank (F));
      end loop;
      P.Key := Full_Key (P);
      return P;
   end Start_Position;

   --------------
   -- Piece_At --
   --------------

   function Piece_At (P : Position; S : Square) return Piece is
     (P.Cells (S));

   -------------
   -- Set_FEN --
   -------------

   function Piece_Of_Char (Ch : Character) return Piece is
     (case Ch is
         when 'P' => W_Pawn,   when 'N' => W_Knight, when 'B' => W_Bishop,
         when 'R' => W_Rook,   when 'Q' => W_Queen,  when 'K' => W_King,
         when 'p' => B_Pawn,   when 'n' => B_Knight, when 'b' => B_Bishop,
         when 'r' => B_Rook,   when 'q' => B_Queen,  when 'k' => B_King,
         when others => Empty);

   procedure Set_FEN
     (Text : String; P : out Position; Status : out FEN_Status)
   is
      Q : Position :=
        (Cells    => [others => Empty],
         Side     => White,
         Castling => (others => False),
         Has_EP   => False,
         EP       => 0,
         Halfmove => 0,
         Fullmove => 1,
         Kings    => [others => 0],
         Key      => 0);
      I : Natural := Text'First;

      function At_End return Boolean is (I > Text'Last);

      --  Skips exactly one space between fields.
      function Skip_Space return Boolean is
      begin
         if At_End or else Text (I) /= ' ' then
            return False;
         end if;
         I := I + 1;
         return not At_End;
      end Skip_Space;

      procedure Read_Number (Value : out Natural; Valid : out Boolean) is
      begin
         Value := 0;
         Valid := False;
         while not At_End and then Text (I) in '0' .. '9' loop
            if Value > 999 then
               Valid := False;
               return;
            end if;
            Value := Value * 10 + (Character'Pos (Text (I)) - Character'Pos ('0'));
            I := I + 1;
            Valid := True;
         end loop;
      end Read_Number;

      procedure Fail (S : FEN_Status) is
      begin
         Status := S;
         P := Start_Position;
      end Fail;

      Rank  : Integer := 7;
      File  : Integer := 0;
      N     : Natural;
      Valid : Boolean;
   begin
      if Text'Length > Max_FEN then
         Fail (Too_Long);
         return;
      end if;

      --  1. Piece placement
      loop
         if At_End then
            Fail (Bad_Fields);
            return;
         end if;
         declare
            Ch : constant Character := Text (I);
         begin
            I := I + 1;
            if Ch = ' ' then
               if Rank /= 0 or else File /= 8 then
                  Fail (Bad_Placement);
                  return;
               end if;
               exit;
            elsif Ch = '/' then
               if File /= 8 or else Rank = 0 then
                  Fail (Bad_Placement);
                  return;
               end if;
               Rank := Rank - 1;
               File := 0;
            elsif Ch in '1' .. '8' then
               File := File + (Character'Pos (Ch) - Character'Pos ('0'));
               if File > 8 then
                  Fail (Bad_Placement);
                  return;
               end if;
            elsif Piece_Of_Char (Ch) /= Empty then
               if File > 7 then
                  Fail (Bad_Placement);
                  return;
               end if;
               Q.Cells (Make_Square (File, Rank)) := Piece_Of_Char (Ch);
               if Ch = 'K' then
                  Q.Kings (White) := Make_Square (File, Rank);
               elsif Ch = 'k' then
                  Q.Kings (Black) := Make_Square (File, Rank);
               end if;
               File := File + 1;
            else
               Fail (Bad_Placement);
               return;
            end if;
         end;
      end loop;

      --  2. Side to move
      if At_End then
         Fail (Bad_Fields);
         return;
      end if;
      case Text (I) is
         when 'w' => Q.Side := White;
         when 'b' => Q.Side := Black;
         when others =>
            Fail (Bad_Side);
            return;
      end case;
      I := I + 1;
      if not Skip_Space then
         Fail (Bad_Fields);
         return;
      end if;

      --  3. Castling rights
      if Text (I) = '-' then
         I := I + 1;
      else
         while not At_End and then Text (I) /= ' ' loop
            case Text (I) is
               when 'K' => Q.Castling.White_King_Side := True;
               when 'Q' => Q.Castling.White_Queen_Side := True;
               when 'k' => Q.Castling.Black_King_Side := True;
               when 'q' => Q.Castling.Black_Queen_Side := True;
               when others =>
                  Fail (Bad_Castling);
                  return;
            end case;
            I := I + 1;
         end loop;
      end if;
      if not Skip_Space then
         Fail (Bad_Fields);
         return;
      end if;

      --  4. En-passant target
      if Text (I) = '-' then
         I := I + 1;
      elsif Text (I) in 'a' .. 'h'
        and then I < Text'Last
        and then Text (I + 1) in '3' | '6'
      then
         Q.Has_EP := True;
         Q.EP := Make_Square (Character'Pos (Text (I)) - Character'Pos ('a'),
                              Character'Pos (Text (I + 1)) - Character'Pos ('1'));
         I := I + 2;
      else
         Fail (Bad_EP);
         return;
      end if;

      --  5./6. Halfmove clock and fullmove number (optional as a pair)
      if not At_End then
         if not Skip_Space then
            Fail (Bad_Fields);
            return;
         end if;
         Read_Number (N, Valid);
         if not Valid or else N > Halfmove_Count'Last then
            Fail (Bad_Counter);
            return;
         end if;
         Q.Halfmove := N;
         if not Skip_Space then
            Fail (Bad_Fields);
            return;
         end if;
         Read_Number (N, Valid);
         if not Valid or else N not in Fullmove_Count then
            Fail (Bad_Counter);
            return;
         end if;
         Q.Fullmove := N;
         if not At_End then
            Fail (Bad_Fields);
            return;
         end if;
      end if;

      Q.Key := Full_Key (Q);
      if not Is_Valid (Q) then
         Fail (Bad_Position);
         return;
      end if;
      P := Q;
      Status := OK;
   end Set_FEN;

   -------------
   -- Get_FEN --
   -------------

   function Char_Of_Piece (X : Real_Piece) return Character is
     (case X is
         when W_Pawn => 'P',   when W_Knight => 'N', when W_Bishop => 'B',
         when W_Rook => 'R',   when W_Queen => 'Q',  when W_King => 'K',
         when B_Pawn => 'p',   when B_Knight => 'n', when B_Bishop => 'b',
         when B_Rook => 'r',   when B_Queen => 'q',  when B_King => 'k');

   function Get_FEN (P : Position) return FEN_Text is
      R : FEN_Text := (Data => [others => ' '], Len => 0);

      procedure Put (Ch : Character) is
      begin
         pragma Assert (R.Len < Max_FEN);
         R.Len := R.Len + 1;
         R.Data (R.Len) := Ch;
      end Put;

      procedure Put_Number (N : Natural) is
         Digits_Buf : String (1 .. 5);
         Count      : Natural := 0;
         V          : Natural := N;
      begin
         loop
            Count := Count + 1;
            Digits_Buf (Count) := Character'Val (Character'Pos ('0') + V mod 10);
            V := V / 10;
            exit when V = 0 or else Count = Digits_Buf'Last;
         end loop;
         for K in reverse 1 .. Count loop
            Put (Digits_Buf (K));
         end loop;
      end Put_Number;

      Empty_Run : Natural;
   begin
      for Rank in reverse Rank_Index loop
         Empty_Run := 0;
         for File in File_Index loop
            declare
               X : constant Piece := P.Cells (Make_Square (File, Rank));
            begin
               if X = Empty then
                  Empty_Run := Empty_Run + 1;
               else
                  if Empty_Run > 0 then
                     Put_Number (Empty_Run);
                     Empty_Run := 0;
                  end if;
                  Put (Char_Of_Piece (X));
               end if;
            end;
         end loop;
         if Empty_Run > 0 then
            Put_Number (Empty_Run);
         end if;
         if Rank > 0 then
            Put ('/');
         end if;
      end loop;

      Put (' ');
      Put ((if P.Side = White then 'w' else 'b'));
      Put (' ');
      if P.Castling = (others => False) then
         Put ('-');
      else
         if P.Castling.White_King_Side then Put ('K'); end if;
         if P.Castling.White_Queen_Side then Put ('Q'); end if;
         if P.Castling.Black_King_Side then Put ('k'); end if;
         if P.Castling.Black_Queen_Side then Put ('q'); end if;
      end if;
      Put (' ');
      if P.Has_EP then
         Put (Character'Val (Character'Pos ('a') + File_Of (P.EP)));
         Put (Character'Val (Character'Pos ('1') + Rank_Of (P.EP)));
      else
         Put ('-');
      end if;
      Put (' ');
      Put_Number (P.Halfmove);
      Put (' ');
      Put_Number (P.Fullmove);
      return R;
   end Get_FEN;

   ----------------
   -- Board_Hash --
   ----------------

   function Board_Hash (P : Position) return Interfaces.Unsigned_64 is
     (P.Key);

end Chess.Board;
