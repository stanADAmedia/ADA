with Ada.Directories;
with Ada.Streams.Stream_IO;
with Interfaces;

package body Type_Faces is

   use Ada.Streams;
   use Interfaces;

   type Coverage is array (Natural range <>) of Unsigned_8;
   type Coverage_Access is access Coverage;

   type Glyph is record
      Advance : Float := 0.0;
      DX, DY  : Integer := 0;
      W, H    : Natural := 0;
      Bits    : Coverage_Access;
   end record;
   type Glyph_Access is access Glyph;

   Max_Code : constant := 16#2400#;
   type Glyph_Table is array (0 .. Max_Code) of Glyph_Access;
   type Table_Access is access Glyph_Table;

   Faces : array (Face) of Table_Access;

   ------------------------------------------------------------------------

   procedure Load (Path : String) is
      use Stream_IO;
      Size : constant Stream_Element_Offset :=
        Stream_Element_Offset (Ada.Directories.Size (Path));
      type Data_Access is access Stream_Element_Array;
      Data : constant Data_Access := new Stream_Element_Array (0 .. Size - 1);
      File : File_Type;
      Last : Stream_Element_Offset;
      Pos  : Stream_Element_Offset := 0;

      function U8 return Natural is
         V : constant Natural := Natural (Data (Pos));
      begin
         Pos := Pos + 1;
         return V;
      end U8;
      function U16 return Natural is (U8 + 256 * U8);
      function S16 return Integer is
         V : constant Natural := U16;
      begin
         return (if V >= 2 ** 15 then V - 2 ** 16 else V);
      end S16;
      function U32 return Unsigned_32 is
         V : Unsigned_32 := 0;
      begin
         for I in 0 .. 3 loop
            V := V or Shift_Left (Unsigned_32 (U8), 8 * I);
         end loop;
         return V;
      end U32;
      function S32 return Integer is
         V : constant Unsigned_32 := U32;
      begin
         return (if V >= 2 ** 31 then Integer (Long_Long_Integer (V) - 2 ** 32)
                 else Integer (V));
      end S32;
   begin
      Open (File, In_File, Path);
      Read (File, Data.all, Last);
      Close (File);

      Pos := 4;  --  "ATL1"
      if U16 /= Face'Pos (Face'Last) + 1 then
         raise Program_Error with "atlas does not match type Face";
      end if;
      for F in Face loop
         Faces (F) := new Glyph_Table'(others => null);
         declare
            Size_Px : constant Natural := U16 with Unreferenced;
            Ascent  : constant Natural := U16 with Unreferenced;
            Count   : constant Unsigned_32 := U32;
         begin
            for I in 1 .. Count loop
               declare
                  Code : constant Natural := Natural (U32);
                  G    : constant Glyph_Access := new Glyph;
               begin
                  G.Advance := Float (S32) / 64.0;
                  G.DX := S16;
                  G.DY := S16;
                  G.W  := U16;
                  G.H  := U16;
                  G.Bits := new Coverage (0 .. G.W * G.H - 1);
                  for K in G.Bits'Range loop
                     G.Bits (K) := Unsigned_8 (U8);
                  end loop;
                  if Code <= Max_Code then
                     Faces (F) (Code) := G;
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Load;

   ------------------------------------------------------------------------
   --  UTF-8

   procedure Next (S : String; I : in out Positive; Code : out Natural) is
      B : constant Natural := Character'Pos (S (I));
      N : Natural;
   begin
      if B < 16#80# then
         Code := B;
         N := 0;
      elsif B < 16#E0# then
         Code := B mod 16#20#;
         N := 1;
      elsif B < 16#F0# then
         Code := B mod 16#10#;
         N := 2;
      else
         Code := B mod 16#08#;
         N := 3;
      end if;
      for K in 1 .. N loop
         Code := Code * 64 + Character'Pos (S (I + K)) mod 64;
      end loop;
      I := I + N + 1;
   end Next;

   function Find (F : Face; Code : Natural) return Glyph_Access is
     (if Code <= Max_Code then Faces (F) (Code) else null);

   function Width (F : Face; S : String; Tracking : Float := 0.0) return Float is
      I    : Positive := S'First;
      Code : Natural;
      W    : Float := 0.0;
      G    : Glyph_Access;
   begin
      while I <= S'Last loop
         Next (S, I, Code);
         G := Find (F, Code);
         if G /= null then
            W := W + G.Advance + Tracking;
         end if;
      end loop;
      return (if W > 0.0 then W - Tracking else 0.0);
   end Width;

   procedure Draw_Char (F : Face; X, Baseline : Float; Code_Point : Natural;
                        C : Canvas.Color; Alpha : Float; Advance : out Float) is
      G : constant Glyph_Access := Find (F, Code_Point);
   begin
      Advance := 0.0;
      if G = null then
         return;
      end if;
      Advance := G.Advance;
      if Alpha <= 0.0 or else G.W = 0 then
         return;
      end if;
      if abs (Canvas.View_Zoom - 1.0) > 1.0e-4 then
         --  Под камерой: глиф масштабируется с билинейной выборкой покрытия.
         declare
            Z   : constant Float := Canvas.View_Zoom;
            SX0 : constant Float := Canvas.VX (X + Float (G.DX));
            SY0 : constant Float := Canvas.VY (Float'Rounding (Baseline) + Float (G.DY));
            U, V, FU, FV, A : Float;
            IU, IV : Integer;
            function Cov (I, J : Integer) return Float is
              (if I in 0 .. G.W - 1 and then J in 0 .. G.H - 1
               then Float (G.Bits (J * G.W + I)) / 255.0 else 0.0);
         begin
            for PY in Integer (Float'Floor (SY0)) - 1 .. Integer (Float'Ceiling (SY0 + Float (G.H) * Z)) loop
               V  := (Float (PY) + 0.5 - SY0) / Z - 0.5;
               IV := Integer (Float'Floor (V));
               FV := V - Float (IV);
               for PX in Integer (Float'Floor (SX0)) - 1 .. Integer (Float'Ceiling (SX0 + Float (G.W) * Z)) loop
                  U  := (Float (PX) + 0.5 - SX0) / Z - 0.5;
                  IU := Integer (Float'Floor (U));
                  FU := U - Float (IU);
                  A := (Cov (IU, IV) * (1.0 - FU) + Cov (IU + 1, IV) * FU) * (1.0 - FV)
                     + (Cov (IU, IV + 1) * (1.0 - FU) + Cov (IU + 1, IV + 1) * FU) * FV;
                  if A > 0.0 then
                     Canvas.Plot (PX, PY, C, Alpha * A);
                  end if;
               end loop;
            end loop;
         end;
         return;
      end if;
      declare
         GX   : constant Float   := Canvas.VX (X) + Float (G.DX);
         FX   : constant Integer := Integer (Float'Floor (GX));
         Frac : constant Float   := GX - Float (FX);
         Y0   : constant Integer := Integer (Float'Rounding (Canvas.VY (Baseline))) + G.DY;
         A    : Float;
      begin
         for J in 0 .. G.H - 1 loop
            for I in 0 .. G.W - 1 loop
               A := Alpha * Float (G.Bits (J * G.W + I)) / 255.0;
               if A > 0.0 then
                  --  Дробное смещение по горизонтали — текст едет плавно.
                  Canvas.Plot (FX + I,     Y0 + J, C, A * (1.0 - Frac));
                  Canvas.Plot (FX + I + 1, Y0 + J, C, A * Frac);
               end if;
            end loop;
         end loop;
      end;
   end Draw_Char;

   procedure Draw (F : Face; X, Baseline : Float; S : String;
                   C : Canvas.Color; Alpha : Float := 1.0;
                   Tracking : Float := 0.0) is
      I    : Positive := S'First;
      Code : Natural;
      Pen  : Float := X;
      Adv  : Float;
   begin
      while I <= S'Last loop
         Next (S, I, Code);
         Draw_Char (F, Pen, Baseline, Code, C, Alpha, Adv);
         Pen := Pen + Adv + Tracking;
      end loop;
   end Draw;

   procedure Draw_Right (F : Face; X, Baseline : Float; S : String;
                         C : Canvas.Color; Alpha : Float := 1.0;
                         Tracking : Float := 0.0) is
   begin
      Draw (F, X - Width (F, S, Tracking), Baseline, S, C, Alpha, Tracking);
   end Draw_Right;

   function Subscript (N : Natural) return String is
      Img : constant String := Natural'Image (N);
      R   : String (1 .. 3 * (Img'Length - 1));
      K   : Natural := 0;
   begin
      for Ch of Img (Img'First + 1 .. Img'Last) loop
         --  U+2080 .. U+2089 = E2 82 80 .. E2 82 89
         R (K + 1 .. K + 3) :=
           Character'Val (16#E2#) & Character'Val (16#82#)
           & Character'Val (16#80# + Character'Pos (Ch) - Character'Pos ('0'));
         K := K + 3;
      end loop;
      return R;
   end Subscript;

end Type_Faces;
