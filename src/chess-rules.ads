--  Material-based draw rules (FIDE 5.2.2 dead position, 6.9 flag fall).
with Chess.Types; use Chess.Types;
with Chess.Board; use Chess.Board;

package Chess.Rules is

   --  Dead position by material: K v K, K+minor v K, or only bishops
   --  besides the kings, all on squares of one colour.
   function Insufficient_Material (P : Position) return Boolean;

   --  False when C cannot checkmate by any legal sequence (bare king, or a
   --  lone minor against a bare king, or a dead position). Used for flag
   --  fall: the flagged side's opponent must be able to mate to win.
   function Can_Mate (P : Position; C : Color) return Boolean;

   --  A draw by material for the search: Insufficient_Material, and also
   --  no pawn, rook or queen with at most one minor piece per side.
   function Is_Dead (P : Position) return Boolean;

end Chess.Rules;
