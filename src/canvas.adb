with Ada.Numerics.Elementary_Functions;
with GNAT.OS_Lib;
with Interfaces;

package body Canvas is

   use Ada.Numerics.Elementary_Functions;
   use Interfaces;

   type Plane is array (0 .. Height - 1, 0 .. Width - 1) of Color;
   type Plane_Access is access Plane;
   Buf : constant Plane_Access := new Plane;

   type Byte_Array is array (Natural range <>) of Unsigned_8;
   type Byte_Access is access Byte_Array;
   Bytes : constant Byte_Access := new Byte_Array (0 .. Width * Height * 3 - 1);

   function Clamp (X : Float) return Float is
     (Float'Max (0.0, Float'Min (1.0, X)));

   function Mix (A, B : Color; T : Float) return Color is
     ((A.R + (B.R - A.R) * T, A.G + (B.G - A.G) * T, A.B + (B.B - A.B) * T));

   procedure Plot (X, Y : Integer; C : Color; A : Float) is
   begin
      if A > 0.0 and then X in 0 .. Width - 1 and then Y in 0 .. Height - 1 then
         declare
            P : Color renames Buf (Y, X);
            K : constant Float := Float'Min (A, 1.0);
         begin
            P.R := P.R + (C.R - P.R) * K;
            P.G := P.G + (C.G - P.G) * K;
            P.B := P.B + (C.B - P.B) * K;
         end;
      end if;
   end Plot;

   procedure Clear (C : Color) is
   begin
      for Y in Buf'Range (1) loop
         for X in Buf'Range (2) loop
            Buf (Y, X) := C;
         end loop;
      end loop;
   end Clear;

   Zoom_V : Float := 1.0;
   Focus_XV : Float := Float (Width) / 2.0;
   Focus_YV : Float := Float (Height) / 2.0;

   procedure Set_View (Zoom, Focus_X, Focus_Y : Float) is
   begin
      Zoom_V := Zoom; Focus_XV := Focus_X; Focus_YV := Focus_Y;
   end Set_View;

   procedure Reset_View is
   begin
      Set_View (1.0, Float (Width) / 2.0, Float (Height) / 2.0);
   end Reset_View;

   function View_Zoom return Float is (Zoom_V);
   function Identity return Boolean is
     (Zoom_V = 1.0 and then Focus_XV = Float (Width) / 2.0 and then Focus_YV = Float (Height) / 2.0);
   function VX (X : Float) return Float is
     (if Identity then X else Float (Width) / 2.0 + (X - Focus_XV) * Zoom_V);
   function VY (Y : Float) return Float is
     (if Identity then Y else Float (Height) / 2.0 + (Y - Focus_YV) * Zoom_V);

   function Lo (V : Float) return Integer is
     (Integer'Max (0, Integer (Float'Floor (V))));
   function Hi (V : Float; Limit : Integer) return Integer is
     (Integer'Min (Limit - 1, Integer (Float'Ceiling (V)) - 1));

   procedure Raw_Rect (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float := 1.0) is
      CX, CY : Float;
   begin
      if X1 <= X0 or else Y1 <= Y0 or else Alpha <= 0.0 then
         return;
      end if;
      for Y in Lo (Y0) .. Hi (Y1, Height) loop
         CY := Float'Min (Float (Y + 1), Y1) - Float'Max (Float (Y), Y0);
         for X in Lo (X0) .. Hi (X1, Width) loop
            CX := Float'Min (Float (X + 1), X1) - Float'Max (Float (X), X0);
            Plot (X, Y, C, Alpha * CX * CY);
         end loop;
      end loop;
   end Raw_Rect;


   procedure Raw_Disc (CX, CY, R : Float; C : Color; Alpha : Float := 1.0) is
      D : Float;
   begin
      if Alpha <= 0.0 then
         return;
      end if;
      for Y in Lo (CY - R - 1.0) .. Hi (CY + R + 1.0, Height) loop
         for X in Lo (CX - R - 1.0) .. Hi (CX + R + 1.0, Width) loop
            D := Sqrt ((Float (X) + 0.5 - CX) ** 2 + (Float (Y) + 0.5 - CY) ** 2);
            Plot (X, Y, C, Alpha * Clamp (R - D + 0.5));
         end loop;
      end loop;
   end Raw_Disc;

   procedure Raw_Ring (CX, CY, R, Thick : Float; C : Color; Alpha : Float := 1.0) is
      D : Float;
   begin
      if Alpha <= 0.0 then
         return;
      end if;
      for Y in Lo (CY - R - Thick - 1.0) .. Hi (CY + R + Thick + 1.0, Height) loop
         for X in Lo (CX - R - Thick - 1.0) .. Hi (CX + R + Thick + 1.0, Width) loop
            D := Sqrt ((Float (X) + 0.5 - CX) ** 2 + (Float (Y) + 0.5 - CY) ** 2);
            Plot (X, Y, C, Alpha * Clamp (Thick / 2.0 + 0.5 - abs (D - R)));
         end loop;
      end loop;
   end Raw_Ring;

   procedure Raw_Round_Box (X0, Y0, X1, Y1, Radius : Float; C : Color;
                        Thick : Float := 0.0; Alpha : Float := 1.0) is
      MX : constant Float := (X0 + X1) / 2.0;
      MY : constant Float := (Y0 + Y1) / 2.0;
      HX : constant Float := (X1 - X0) / 2.0 - Radius;
      HY : constant Float := (Y1 - Y0) / 2.0 - Radius;
      QX, QY, D, Cov : Float;
   begin
      for Y in Lo (Y0 - 1.0) .. Hi (Y1 + 1.0, Height) loop
         for X in Lo (X0 - 1.0) .. Hi (X1 + 1.0, Width) loop
            QX := abs (Float (X) + 0.5 - MX) - HX;
            QY := abs (Float (Y) + 0.5 - MY) - HY;
            D  := Sqrt (Float'Max (QX, 0.0) ** 2 + Float'Max (QY, 0.0) ** 2)
                  + Float'Min (Float'Max (QX, QY), 0.0) - Radius;
            Cov := (if Thick > 0.0 then Clamp (Thick / 2.0 + 0.5 - abs (D + Thick / 2.0))
                    else Clamp (0.5 - D));
            Plot (X, Y, C, Alpha * Cov);
         end loop;
      end loop;
   end Raw_Round_Box;

   procedure Raw_Line (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float := 1.0;
                   Clip_X0 : Float := 0.0; Clip_Y0 : Float := 0.0;
                   Clip_X1 : Float := Float (Width);
                   Clip_Y1 : Float := Float (Height)) is
      DX : constant Float := X1 - X0;
      DY : constant Float := Y1 - Y0;
      N  : constant Natural :=
        Natural (Float'Ceiling (Float'Max (abs DX, abs DY)));
      X, Y, F : Float;
      PX, PY  : Integer;

      procedure Put (IX, IY : Integer; A : Float) is
      begin
         if Float (IX) >= Clip_X0 and then Float (IX) < Clip_X1
           and then Float (IY) >= Clip_Y0 and then Float (IY) < Clip_Y1
         then
            Plot (IX, IY, C, Alpha * A);
         end if;
      end Put;
   begin
      if N = 0 then
         return;
      end if;
      for I in 0 .. N loop
         X := X0 + DX * Float (I) / Float (N);
         Y := Y0 + DY * Float (I) / Float (N);
         if abs DX >= abs DY then
            PX := Integer (Float'Floor (X));
            F  := Y - 0.5 - Float'Floor (Y - 0.5);
            PY := Integer (Float'Floor (Y - 0.5));
            Put (PX, PY, 1.0 - F);
            Put (PX, PY + 1, F);
         else
            PY := Integer (Float'Floor (Y));
            F  := X - 0.5 - Float'Floor (X - 0.5);
            PX := Integer (Float'Floor (X - 0.5));
            Put (PX, PY, 1.0 - F);
            Put (PX + 1, PY, F);
         end if;
      end loop;
   end Raw_Line;

   procedure Raw_Circle (CX, CY, R : Float; C : Color; Alpha : Float := 1.0;
                     Clip_X0 : Float := 0.0; Clip_Y0 : Float := 0.0;
                     Clip_X1 : Float := Float (Width);
                     Clip_Y1 : Float := Float (Height)) is
      D : Float;
   begin
      for Y in Lo (Float'Max (CY - R - 2.0, Clip_Y0))
            .. Hi (Float'Min (CY + R + 2.0, Clip_Y1), Height) loop
         for X in Lo (Float'Max (CX - R - 2.0, Clip_X0))
               .. Hi (Float'Min (CX + R + 2.0, Clip_X1), Width) loop
            D := Sqrt ((Float (X) + 0.5 - CX) ** 2 + (Float (Y) + 0.5 - CY) ** 2);
            if abs (D - R) < 1.0 then
               Plot (X, Y, C, Alpha * (1.0 - abs (D - R)));
            end if;
         end loop;
      end loop;
   end Raw_Circle;

   procedure Raw_Sector (CX, CY, R, From_Deg, To_Deg : Float; C : Color;
                     Alpha : Float := 1.0) is
      D, A, Span : Float;
   begin
      Span := To_Deg - From_Deg;
      for Y in Lo (CY - R - 1.0) .. Hi (CY + R + 1.0, Height) loop
         for X in Lo (CX - R - 1.0) .. Hi (CX + R + 1.0, Width) loop
            D := Sqrt ((Float (X) + 0.5 - CX) ** 2 + (Float (Y) + 0.5 - CY) ** 2);
            if D > 0.0 then
               A := Arctan (Float (X) + 0.5 - CX, CY - Float (Y) - 0.5,
                            Cycle => 360.0);
               --  Arctan (Y => east, X => north) gives the compass bearing.
               A := A - From_Deg;
               A := A - 360.0 * Float'Floor (A / 360.0);
               if A <= Span then
                  Plot (X, Y, C, Alpha * Clamp (R - D + 0.5));
               end if;
            end if;
         end loop;
      end loop;
   end Raw_Sector;

   procedure Raw_Hatch (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float := 1.0) is
   begin
      for Y in Lo (Y0) .. Hi (Y1, Height) loop
         for X in Lo (X0) .. Hi (X1, Width) loop
            if (X + Y) mod 3 = 0 then
               Plot (X, Y, C, 0.55 * Alpha);
            end if;
         end loop;
      end loop;
      Raw_Rect (X0, Y0, X1, Y0 + 1.0, C, Alpha);
      Raw_Rect (X0, Y1 - 1.0, X1, Y1, C, Alpha);
      Raw_Rect (X0, Y0, X0 + 1.0, Y1, C, Alpha);
      Raw_Rect (X1 - 1.0, Y0, X1, Y1, C, Alpha);
   end Raw_Hatch;

   ------------------------------------------------------------------------
   --  Примитивы через камеру.

   procedure Rect (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float := 1.0) is
   begin
      Raw_Rect (VX (X0), VY (Y0), VX (X1), VY (Y1), C, Alpha);
   end Rect;

   procedure H_Line (X0, X1, Y : Float; C : Color; Alpha : Float := 1.0) is
   begin
      Rect (X0, Y, X1, Y + 1.0, C, Alpha);
   end H_Line;

   procedure V_Line (X, Y0, Y1 : Float; C : Color; Alpha : Float := 1.0) is
   begin
      Rect (X, Y0, X + 1.0, Y1, C, Alpha);
   end V_Line;

   procedure Disc (CX, CY, R : Float; C : Color; Alpha : Float := 1.0) is
   begin
      Raw_Disc (VX (CX), VY (CY), R * Zoom_V, C, Alpha);
   end Disc;

   procedure Ring (CX, CY, R, Thick : Float; C : Color; Alpha : Float := 1.0) is
   begin
      Raw_Ring (VX (CX), VY (CY), R * Zoom_V, Thick * Zoom_V, C, Alpha);
   end Ring;

   procedure Round_Box (X0, Y0, X1, Y1, Radius : Float; C : Color;
                        Thick : Float := 0.0; Alpha : Float := 1.0) is
   begin
      Raw_Round_Box (VX (X0), VY (Y0), VX (X1), VY (Y1), Radius * Zoom_V, C,
                     Thick * Zoom_V, Alpha);
   end Round_Box;

   procedure Line (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float := 1.0;
                   Clip_X0 : Float := 0.0; Clip_Y0 : Float := 0.0;
                   Clip_X1 : Float := Float (Width);
                   Clip_Y1 : Float := Float (Height)) is
   begin
      Raw_Line (VX (X0), VY (Y0), VX (X1), VY (Y1), C, Alpha,
                VX (Clip_X0), VY (Clip_Y0), VX (Clip_X1), VY (Clip_Y1));
   end Line;

   procedure Circle (CX, CY, R : Float; C : Color; Alpha : Float := 1.0;
                     Clip_X0 : Float := 0.0; Clip_Y0 : Float := 0.0;
                     Clip_X1 : Float := Float (Width);
                     Clip_Y1 : Float := Float (Height)) is
   begin
      Raw_Circle (VX (CX), VY (CY), R * Zoom_V, C, Alpha,
                  VX (Clip_X0), VY (Clip_Y0), VX (Clip_X1), VY (Clip_Y1));
   end Circle;

   procedure Sector (CX, CY, R, From_Deg, To_Deg : Float; C : Color;
                     Alpha : Float := 1.0) is
   begin
      Raw_Sector (VX (CX), VY (CY), R * Zoom_V, From_Deg, To_Deg, C, Alpha);
   end Sector;

   procedure Hatch (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float := 1.0) is
   begin
      Raw_Hatch (VX (X0), VY (Y0), VX (X1), VY (Y1), C, Alpha);
   end Hatch;

   Saved : constant Plane_Access := new Plane;

   procedure Save is
   begin
      Saved.all := Buf.all;
   end Save;

   procedure Blend_Saved (A : Float) is
      K : constant Float := Clamp (A);
   begin
      for Y in Buf'Range (1) loop
         for X in Buf'Range (2) loop
            declare
               P : Color renames Buf (Y, X);
               Q : Color renames Saved (Y, X);
            begin
               P := (Q.R + (P.R - Q.R) * K, Q.G + (P.G - Q.G) * K, Q.B + (P.B - Q.B) * K);
            end;
         end loop;
      end loop;
   end Blend_Saved;

   --  Упорядоченный дизеринг 4 × 4: тёмные градиенты не расслаиваются
   --  на полосы ни в 8 битах, ни после сжатия H.264.
   Bayer : constant array (0 .. 3, 0 .. 3) of Float :=
     [[0.0, 8.0, 2.0, 10.0], [12.0, 4.0, 14.0, 6.0],
      [3.0, 11.0, 1.0, 9.0], [15.0, 7.0, 13.0, 5.0]];

   procedure Emit is
      I     : Natural := 0;
      Done  : Natural := 0;
      Wrote : Integer;
      D     : Float;
      function To_Byte (V : Float) return Unsigned_8 is
        (Unsigned_8 (Float'Min (255.0, Float'Floor (Clamp (V) * 255.0 + D))));
   begin
      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            D := (Bayer (Y mod 4, X mod 4) + 0.5) / 16.0;
            Bytes (I)     := To_Byte (Buf (Y, X).R);
            Bytes (I + 1) := To_Byte (Buf (Y, X).G);
            Bytes (I + 2) := To_Byte (Buf (Y, X).B);
            I := I + 3;
         end loop;
      end loop;
      while Done < Bytes'Length loop
         Wrote := GNAT.OS_Lib.Write
           (GNAT.OS_Lib.Standout, Bytes (Done)'Address, Bytes'Length - Done);
         if Wrote <= 0 then
            raise Program_Error with "stdout closed";
         end if;
         Done := Done + Wrote;
      end loop;
   end Emit;

end Canvas;
