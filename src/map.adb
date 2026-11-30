with Ada.Directories;
with Ada.Streams.Stream_IO;
with Interfaces;

package body Map is

   use Ada.Streams;
   use Interfaces;

   type Float_Array is array (Positive range <>) of Float;
   type Float_Access is access Float_Array;

   type Polyline is record
      K              : Kind := Contour;
      First, N       : Natural := 0;     --  точки First + 1 .. First + N
      X0, Y0, X1, Y1 : Float := 0.0;
   end record;
   type Polyline_Array is array (Positive range <>) of Polyline;
   type Polyline_Access is access Polyline_Array;

   type Byte_Array is array (Natural range <>) of Unsigned_8;
   type Byte_Access is access Byte_Array;

   Lines  : Polyline_Access;
   PX, PY : Float_Access;
   Mask   : Byte_Access;
   Mask_W, Mask_H : Natural := 0;
   Mask_X0, Mask_Y0, Mask_Step : Float := 0.0;

   procedure Load (Path : String) is
      use Stream_IO;
      Size : constant Stream_Element_Offset :=
        Stream_Element_Offset (Ada.Directories.Size (Path));
      type Data_Access is access Stream_Element_Array;
      Data : constant Data_Access := new Stream_Element_Array (0 .. Size - 1);
      File : File_Type;
      Last : Stream_Element_Offset;
      Pos  : Stream_Element_Offset := 4;

      function U8 return Natural is
         V : constant Natural := Natural (Data (Pos));
      begin
         Pos := Pos + 1;
         return V;
      end U8;
      function U16 return Natural is (U8 + 256 * U8);
      function U32 return Unsigned_32 is
         V : Unsigned_32 := 0;
      begin
         for I in 0 .. 3 loop
            V := V or Shift_Left (Unsigned_32 (U8), 8 * I);
         end loop;
         return V;
      end U32;
      function F32 return Float is
         B : constant Unsigned_32 := U32;
         F : Float with Import, Address => B'Address;
      begin
         return F;
      end F32;

      Total : Natural := 0;
      Start : Stream_Element_Offset;
   begin
      Open (File, In_File, Path);
      Read (File, Data.all, Last);
      Close (File);
      if Character'Val (Data (0)) /= 'M' or else Character'Val (Data (3)) /= '1' then
         raise Program_Error with "not a map file: " & Path;
      end if;

      Count := Natural (U32);
      Lines := new Polyline_Array (1 .. Count);
      Start := Pos;
      for L in 1 .. Count loop                 --  первый проход: размеры
         Pos := Pos + 1;
         declare
            N : constant Natural := Natural (U32);
         begin
            Total := Total + N;
            Pos := Pos + Stream_Element_Offset (8 * N);
         end;
      end loop;
      PX := new Float_Array (1 .. Total);
      PY := new Float_Array (1 .. Total);

      Pos := Start;
      Total := 0;
      for L in 1 .. Count loop
         declare
            Line : Polyline renames Lines (L);
         begin
            Line.K := Kind'Val (U8);
            Line.N := Natural (U32);
            Line.First := Total;
            Line.X0 := Float'Last;  Line.Y0 := Float'Last;
            Line.X1 := Float'First; Line.Y1 := Float'First;
            for I in 1 .. Line.N loop
               Total := Total + 1;
               PX (Total) := F32;
               PY (Total) := F32;
               Line.X0 := Float'Min (Line.X0, PX (Total));
               Line.X1 := Float'Max (Line.X1, PX (Total));
               Line.Y0 := Float'Min (Line.Y0, PY (Total));
               Line.Y1 := Float'Max (Line.Y1, PY (Total));
            end loop;
         end;
      end loop;

      Mask_W := U16;
      Mask_H := U16;
      Mask_X0 := F32;
      Mask_Y0 := F32;
      Mask_Step := F32;
      Mask := new Byte_Array (0 .. Mask_W * Mask_H - 1);
      for I in Mask'Range loop
         Mask (I) := Unsigned_8 (U8);
      end loop;
   end Load;

   function Kind_Of (L : Positive) return Kind is (Lines (L).K);
   function Points (L : Positive) return Positive is (Lines (L).N);
   function X (L : Positive; I : Positive) return Float is (PX (Lines (L).First + I));
   function Y (L : Positive; I : Positive) return Float is (PY (Lines (L).First + I));

   procedure Bounds (L : Positive; X0, Y0, X1, Y1 : out Float) is
   begin
      X0 := Lines (L).X0; Y0 := Lines (L).Y0;
      X1 := Lines (L).X1; Y1 := Lines (L).Y1;
   end Bounds;

   function Water (WX, WY : Float) return Float is
      GX : constant Float := (WX - Mask_X0) / Mask_Step - 0.5;
      GY : constant Float := (WY - Mask_Y0) / Mask_Step - 0.5;
      IX, IY : Integer;
      FX, FY : Float;
      function M (I, J : Integer) return Float is
        (Float (Mask (Integer'Max (0, Integer'Min (Mask_H - 1, J)) * Mask_W
                      + Integer'Max (0, Integer'Min (Mask_W - 1, I)))) / 255.0);
   begin
      if GX < -1.0 or else GY < -1.0
        or else GX > Float (Mask_W) or else GY > Float (Mask_H)
      then
         return 0.0;
      end if;
      IX := Integer (Float'Floor (GX));
      IY := Integer (Float'Floor (GY));
      FX := GX - Float (IX);
      FY := GY - Float (IY);
      return (M (IX, IY) * (1.0 - FX) + M (IX + 1, IY) * FX) * (1.0 - FY)
           + (M (IX, IY + 1) * (1.0 - FX) + M (IX + 1, IY + 1) * FX) * FY;
   end Water;

end Map;
