--  Integer-only host interface (D-004). The host must call ce_init first;
--  the wasm build has no binder, so no elaboration code runs.
with System;
with Interfaces;
with Chess.Board;

package Chess.API is

   procedure Init
     with Export, Convention => C, External_Name => "ce_init";

   --  Piece code at a 0x88 square: 0 empty, 1 .. 6 white PNBRQK,
   --  7 .. 12 black pnbrqk; -1 for a square off the board.
   function Piece_At (Sq : Interfaces.Integer_32) return Interfaces.Integer_32
     with Export, Convention => C, External_Name => "ce_piece_at";

   --  0 white, 1 black.
   function Side_To_Move return Interfaces.Integer_32
     with Export, Convention => C, External_Name => "ce_side_to_move";

   --  FEN of the current position as bytes at Fen_Ptr, Fen_Len long.
   --  Fen_Len refreshes the buffer; call it before reading Fen_Ptr.
   function Fen_Len return Interfaces.Integer_32
     with Export, Convention => C, External_Name => "ce_fen_len";

   function Fen_Ptr return System.Address
     with Export, Convention => C, External_Name => "ce_fen_ptr";

   function Hash_Hi return Interfaces.Unsigned_32
     with Export, Convention => C, External_Name => "ce_hash_hi";

   function Hash_Lo return Interfaces.Unsigned_32
     with Export, Convention => C, External_Name => "ce_hash_lo";

   --  Version_Major * 100 + Version_Minor.
   function Version return Interfaces.Integer_32
     with Export, Convention => C, External_Name => "ce_version";

   --  Ada-side view for native tests.
   function Current return Chess.Board.Position;

end Chess.API;
