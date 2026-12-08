with Ada.Directories;
with Ada.Numerics;
with Ada.Numerics.Elementary_Functions;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;
with Interfaces;
with Bernoulli;
with Canvas;
with Flight;
with Map;
with Score;
with Type_Faces;

package body Loom is

   use Ada.Numerics.Elementary_Functions;
   use Canvas;
   use Score;
   use Type_Faces;

   subtype Index is Bernoulli.Index;

   --  Палитра шкатулки: бумага, чернила, коралл.
   Paper    : constant Color := Hex (16#ECE8E2#);
   Ink      : constant Color := Hex (16#1C1B19#);
   Smoke    : constant Color := Hex (16#6C675F#);
   Graphite : constant Color := Hex (16#A39D94#);
   Iron     : constant Color := Hex (16#B7B1A8#);
   Quiet    : constant Color := Hex (16#8E887F#);
   Coral    : constant Color := Hex (16#F0503B#);
   Card_C   : constant Color := Hex (16#E3DDD3#);

   --  Нити.
   Warp_C   : constant Color := Hex (16#5E5A53#);
   Weft_C   : constant Color := Hex (16#F3EFE9#);
   Water_C  : constant Color := Hex (16#C6D2D1#);

   Margin   : constant Float := 40.0;
   Bar_Y    : constant Float := 76.0;
   Band_Y   : constant Float := 820.0;
   Column_X : constant Float := 700.0;
   Split_Y  : constant Float := 392.0;
   Right_X  : constant Float := 1880.0;

   Threads : constant := 360;              --  нити основы
   Picks   : constant := Degrees;          --  утки: шаги валика
   --  Раскладка станка: в первую минуту — рядом с полями, потом — на весь экран.
   Cell     : Float := 3.0;                --  пикселей на нить
   Cloth_X  : Float := 0.0;                --  левый край ткани
   Fell_Y   : Float := 330.0;              --  опушка: где уток прибивается
   Beam_Y   : Float := 140.0;              --  навой основы
   Heddle_Y : Float := 236.0;              --  глазки ремизок
   Cloth_Bottom : Float := 820.0;          --  ткань уходит за этот край

   procedure Use_Layout (Full : Boolean) is
   begin
      if Full then
         --  5 пикселей на нить: при растяжении на экран с шагом 1,86 мм
         --  (×1,61) это 8,06 точки — нити выходят одинаковой ширины.
         Cell := 5.0;   Cloth_X := (1920.0 - 360.0 * 5.0) / 2.0;
         Beam_Y := 124.0; Heddle_Y := 236.0; Fell_Y := 380.0; Cloth_Bottom := 1080.0;
      else
         Cell := 3.0;   Cloth_X := 700.0 + (1220.0 - 360.0 * 3.0) / 2.0;
         Beam_Y := 140.0; Heddle_Y := 236.0; Fell_Y := 330.0; Cloth_Bottom := 820.0;
      end if;
   end Use_Layout;

   Pick_Seconds : constant Float := 0.5;

   Frames_Per_Pick : constant := 15;

   function Clamp (X : Float) return Float is (Float'Max (0.0, Float'Min (1.0, X)));
   function Image (N : Natural) return String is
     (Ada.Strings.Fixed.Trim (Natural'Image (N), Ada.Strings.Left));

   ------------------------------------------------------------------------
   --  Партитура по шагам: какое число и какая цифра звучат на шаге.

   type Note_Kind is (Silence, Chord_Step, Digit_Step, Breath, Coda);
   type Note is record
      Kind  : Note_Kind := Coda;
      N     : Index := 0;
      Digit : Natural := 0;     --  номер цифры числителя, с 1
      Start : Natural := 0;
   end record;

   function Note_At (Step : Natural) return Note is
   begin
      for N in Index loop
         declare
            Ph : constant Phrase  := Phrase_Of (N);
            F  : constant Natural := Natural (Ph.Start);
            K  : constant Integer := Step - F;
         begin
            if K in 0 .. Ph.Length - 1 then
               if Bernoulli.Is_Zero (N) then
                  return (Silence, N, 0, F);
               elsif K = 0 then
                  return (Chord_Step, N, 0, F);
               elsif K = Ph.Length - 1 then
                  return (Breath, N, 0, F);
               else
                  return (Digit_Step, N, K, F);
               end if;
            end if;
         end;
      end loop;
      return (Kind => Coda, others => <>);
   end Note_At;

   --  Цифра на шаге: 0 .. 9; вне мелодии — 0.
   function Digit_At (Step : Natural) return Natural is
      Nt : constant Note := Note_At (Step);
   begin
      if Nt.Kind = Digit_Step then
         declare
            Num : constant String := Bernoulli.Numerator_Digits (Nt.N);
         begin
            return Character'Pos (Num (Num'First + Nt.Digit - 1)) - Character'Pos ('0');
         end;
      end if;
      return 0;
   end Digit_At;

   ------------------------------------------------------------------------
   --  Рельеф: сетка высот на листе (assets/elev.bin, tools/import_map.py).

   type Height_Grid is array (Natural range <>) of Float;
   type Grid_Access is access Height_Grid;
   Elev : Grid_Access;
   EW, EH : Natural := 0;
   EX0, EY0, EStep : Float := 0.0;

   procedure Load_Elevation (Path : String) is
      use Ada.Streams, Ada.Streams.Stream_IO, Interfaces;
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
      function F32 return Float is
         B : Unsigned_32 := 0;
      begin
         for I in 0 .. 3 loop
            B := B or Shift_Left (Unsigned_32 (U8), 8 * I);
         end loop;
         declare
            F : Float with Import, Address => B'Address;
         begin
            return F;
         end;
      end F32;
   begin
      Open (File, In_File, Path);
      Read (File, Data.all, Last);
      Close (File);
      EW := U16; EH := U16;
      EX0 := F32; EY0 := F32; EStep := F32;
      Elev := new Height_Grid (0 .. EW * EH - 1);
      for I in Elev'Range loop
         Elev (I) := Float (U16) / 10.0;
      end loop;
   end Load_Elevation;

   function Height (WX, WY : Float) return Float is
      GX : constant Float := Float'Max (0.0, Float'Min (Float (EW) - 1.01, (WX - EX0) / EStep - 0.5));
      GY : constant Float := Float'Max (0.0, Float'Min (Float (EH) - 1.01, (WY - EY0) / EStep - 0.5));
      IX : constant Natural := Natural (Float'Floor (GX));
      IY : constant Natural := Natural (Float'Floor (GY));
      FX : constant Float := GX - Float (IX);
      FY : constant Float := GY - Float (IY);
      function E (I, J : Natural) return Float is (Elev (J * EW + I));
   begin
      return (E (IX, IY) * (1.0 - FX) + E (IX + 1, IY) * FX) * (1.0 - FY)
           + (E (IX, IY + 1) * (1.0 - FX) + E (IX + 1, IY + 1) * FX) * FY;
   end Height;

   ------------------------------------------------------------------------
   --  Ткань. Нить основы I и уток S: поднята ли основа и какой уток.

   type Weft_Kind is (Plain_Weft, Water_Weft, Coral_Weft);
   type Warp_Kind is (Plain_Warp, Ribbon_Edge, Track_Warp);

   type Lift_Table is array (0 .. Picks - 1, 0 .. Threads - 1) of Boolean;
   type Weft_Table is array (0 .. Picks - 1, 0 .. Threads - 1) of Weft_Kind;
   type Lift_Access is access Lift_Table;
   type Weft_Access is access Weft_Table;
   Lifted : constant Lift_Access := new Lift_Table;
   Wefts  : constant Weft_Access := new Weft_Table;
   Warps  : array (0 .. Threads - 1) of Warp_Kind := [others => Plain_Warp];

   Center   : constant := Threads / 2;    --  ось трека между нитями 179 и 180
   Lane_T   : constant := 4;              --  нитей на дорожку
   Gap_T    : constant := 4;              --  зазор между регистрами
   Spread   : constant Float := 1.3;      --  точек листа на нить

   --  Первая нить дорожки P (верхний регистр — слева по курсу, как в шкатулке).
   function Lane_First (P : Pitch) return Natural is
     (if P in High_Register
      then Center - Gap_T / 2 - (Natural (P) - 9) * Lane_T
      else Center + Gap_T / 2 + (9 - Natural (P)) * Lane_T);

   Ribbon_Left  : constant := Center - Gap_T / 2 - 10 * Lane_T - 1;
   Ribbon_Right : constant := Center + Gap_T / 2 + 10 * Lane_T;

   --  Переплетение по плотности основы V (0 — светло, 1 — темно).
   --  Цифра числа D сдвигает раппорт: узор ткани меняется вместе с числом.
   function Lift (I, S, D : Natural; V : Float) return Boolean is
      Twill : constant Natural := (I + S + D) mod 4;
      Satin : constant Natural := (3 * I + S + D) mod 8;
   begin
      if V < 0.2 then
         return Satin = 0;          --  уточный атлас
      elsif V < 0.4 then
         return Twill = 0;          --  саржа 1/3
      elsif V < 0.6 then
         return Twill < 2;          --  саржа 2/2
      elsif V < 0.8 then
         return Twill /= 0;         --  саржа 3/1
      else
         return Satin /= 0;         --  основный атлас
      end if;
   end Lift;

   CX, CY, TX, TY : array (0 .. Picks - 1) of Float;

   procedure Prepare (Elevation_Path : String) is
      L : Float;
      A, B : Natural;
   begin
      Load_Elevation (Elevation_Path);
      for S in 0 .. Picks - 1 loop
         CX (S) := Flight.Steps (S).Map_X;
         CY (S) := Flight.Steps (S).Map_Y;
      end loop;
      for S in 0 .. Picks - 1 loop
         A := Integer'Max (S - 3, 0);
         B := Integer'Min (S + 3, Picks - 1);
         TX (S) := CX (B) - CX (A);
         TY (S) := CY (B) - CY (A);
         L := Sqrt (TX (S) ** 2 + TY (S) ** 2);
         if L < 0.01 then
            TX (S) := Sin (Float (Flight.Steps (S).Track), 360.0);
            TY (S) := -Cos (Float (Flight.Steps (S).Track), 360.0);
         else
            TX (S) := TX (S) / L;
            TY (S) := TY (S) / L;
         end if;
      end loop;

      Warps (Ribbon_Left) := Ribbon_Edge;
      Warps (Ribbon_Right) := Ribbon_Edge;
      Warps (Center - 1) := Track_Warp;
      Warps (Center) := Track_Warp;

      for S in 0 .. Picks - 1 loop
         declare
            D    : constant Natural := Digit_At (S);
            Bar  : constant Boolean := Flight.Steps (S).Beat = 1;
         begin
            for I in 0 .. Threads - 1 loop
               declare
                  O  : constant Float := (Float (I) - Float (Center) + 0.5) * Spread;
                  WX : constant Float := CX (S) + TY (S) * O;
                  WY : constant Float := CY (S) - TX (S) * O;
                  H  : constant Float := Height (WX, WY);
                  HE : constant Float := Height (WX + 3.0, WY);
                  HN : constant Float := Height (WX, WY - 3.0);
                  Shade : constant Float := Clamp (0.5 + (HE - H) * 0.5 - (HN - H) * 0.5);
                  V  : constant Float := Clamp (0.05 + 0.5 * (H - 130.0) / 120.0
                                                + 0.3 * (Shade - 0.5));
                  Cn : constant Boolean :=
                    Natural (Float'Floor (H / 10.0)) /= Natural (Float'Floor (HE / 10.0))
                    or else Natural (Float'Floor (H / 10.0)) /= Natural (Float'Floor (HN / 10.0));
                  Wt : constant Float := Map.Water (WX, WY);
                  In_Ribbon : constant Boolean := I > Ribbon_Left and then I < Ribbon_Right;
               begin
                  Wefts (S, I) := (if Wt > 0.5 then Water_Weft else Plain_Weft);
                  if Warps (I) /= Plain_Warp then
                     Lifted (S, I) := (S + I) mod 2 = 0;
                  elsif In_Ribbon then
                     --  Лента партитуры: светлое полотно, такт — плотный ряд.
                     Lifted (S, I) := (if Bar then (S + I) mod 2 = 0 else Lift (I, S, D, 0.1));
                  elsif Cn and then Wt <= 0.5 then
                     Lifted (S, I) := True;       --  горизонталь — нить основы сверху
                  else
                     Lifted (S, I) := Lift (I, S, D, (if Wt > 0.5 then 0.05 else V));
                  end if;
               end;
            end loop;
         end;
      end loop;

      --  Штифты — коралловые стежки на своих дорожках.
      for P of Score.Pins loop
         declare
            S  : constant Natural := Natural (P.At_Degree);
            F0 : constant Natural := Lane_First (P.Note);
         begin
            for I in F0 .. F0 + Lane_T - 1 loop
               if P.Kind = Numerator or else I = F0 or else I = F0 + Lane_T - 1 then
                  Wefts (S, I) := Coral_Weft;
                  Lifted (S, I) := False;
               end if;
            end loop;
         end;
      end loop;
   end Prepare;

   ------------------------------------------------------------------------
   --  Рисование ткани: клетка нить × уток, Size пикселей.

   procedure Draw_Cell (X, Y, Size : Float; S, I : Natural; Alpha : Float := 1.0) is
      Up : constant Boolean := Lifted (S, I);
      W  : constant Color := (case Warps (I) is
                                when Track_Warp  => Coral,
                                when Ribbon_Edge => Ink,
                                when Plain_Warp  => Warp_C);
      F  : constant Color := (case Wefts (S, I) is
                                when Coral_Weft => Coral,
                                when Water_Weft => Water_C,
                                when Plain_Weft => Weft_C);
   begin
      if Up then
         Rect (X, Y, X + Size, Y + Size, W, Alpha);
         if Size >= 3.0 then
            Rect (X + Size - 1.0, Y, X + Size, Y + Size, Mix (W, Ink, 0.35), Alpha);
         end if;
      else
         Rect (X, Y, X + Size, Y + Size, F, Alpha);
         if Size >= 3.0 then
            Rect (X, Y + Size - 1.0, X + Size, Y + Size, Mix (F, Warp_C, 0.18), Alpha);
         end if;
      end if;
   end Draw_Cell;

   --  Толстая линия из дисков.
   procedure Stroke (X0, Y0, X1, Y1, R : Float; C : Color) is
      L : constant Float := Sqrt ((X1 - X0) ** 2 + (Y1 - Y0) ** 2);
      N : constant Natural := Natural (Float'Max (1.0, Float'Ceiling (L / Float'Max (0.7, R * 0.5))));
   begin
      for J in 0 .. N loop
         Disc (X0 + (X1 - X0) * Float (J) / Float (N), Y0 + (Y1 - Y0) * Float (J) / Float (N), R, C);
      end loop;
   end Stroke;

   function Ring_Of (Age, Tau : Float) return Float is
     (if Age < 0.0 or else Age > 8.0 * Tau then 0.0
      else Clamp (Age / 0.06) * Exp (-Age / Tau));

   --  Самолёт, как в шкатулке: крыло лежит на опушке поперёк ленты партитуры
   --  и служит гребёнкой — язычок вспыхивает, когда на станке ткут его стежок.
   --  Ткань — развёрнутая карта маршрута, поэтому самолёт летит к навою
   --  и кренится в разворотах.
   procedure Draw_Plane (S : Natural; F : Float) is
      Position : constant Float := Float (S) + F;
      Ahead : constant Natural := Natural'Min (Picks - 1, S + 4);
      Behind : constant Natural := Integer'Max (0, S - 4);
      Turn  : constant Float :=
        Float ((Flight.Steps (Ahead).Track - Flight.Steps (Behind).Track + 540) mod 360 - 180);
      Bank  : constant Float := Float'Max (-14.0, Float'Min (14.0, Turn * 0.7));
      DX    : constant Float := Sin (Bank, 360.0);          --  нос
      DY    : constant Float := -Cos (Bank, 360.0);
      NX    : constant Float := -DY;                        --  крыло вправо
      NY    : constant Float := DX;
      X     : constant Float := Cloth_X + Float (Center) * Cell;
      Y     : constant Float := Fell_Y;
      Span  : constant Float := Float (Ribbon_Right - Ribbon_Left) * Cell / 2.0 + 10.0;
      Last  : array (Pitch) of Float := [others => Float'Last];
      A, E, O : Float;
   begin
      for P of Score.Pins loop
         A := Position - Float (P.At_Degree);
         if A >= 0.0 and then A < Last (P.Note) then
            Last (P.Note) := A;
         end if;
      end loop;

      Circle (X, Y, Span + 34.0, Coral, 0.5);
      Stroke (X - NX * Span, Y - NY * Span, X + NX * Span, Y + NY * Span, 1.6, Ink);
      for P in Pitch loop
         E := Ring_Of (Last (P) * Pick_Seconds, 1.2);
         --  Смещение язычка по крылу — там, где его дорожка на ткани.
         O := (Float (Lane_First (P)) + Float (Lane_T) / 2.0 - Float (Center)) * Cell;
         Stroke (X + NX * O - DX * (7.0 + 3.0 * E), Y + NY * O - DY * (7.0 + 3.0 * E),
                 X + NX * O + DX * 7.0, Y + NY * O + DY * 7.0,
                 1.0 + 1.4 * E, Mix (Quiet, Coral, E));
      end loop;
      Stroke (X - DX * Span * 0.95, Y - DY * Span * 0.95, X + DX * Span * 0.9, Y + DY * Span * 0.9,
              5.5 * Cell / 3.0, Coral);
      Disc (X + DX * Span * 0.9, Y + DY * Span * 0.9, 6.5 * Cell / 3.0, Coral);
      for Side in 0 .. 1 loop
         declare
            K : constant Float := (if Side = 0 then -1.0 else 1.0);
         begin
            Stroke (X + DX * Span * 0.2, Y + DY * Span * 0.2,
                    X + K * NX * (Span - 6.0) - DX * Span * 0.3,
                    Y + K * NY * (Span - 6.0) - DY * Span * 0.3, 3.4 * Cell / 3.0, Coral);
            Stroke (X - DX * Span * 0.78, Y - DY * Span * 0.78,
                    X + K * NX * Span * 0.36 - DX * Span * 0.95,
                    Y + K * NY * Span * 0.36 - DY * Span * 0.95, 2.6 * Cell / 3.0, Coral);
         end;
      end loop;
   end Draw_Plane;

   --  Станок во время утка S, доля F: основа, ремизки, бёрдо, челнок, ткань.
   procedure Draw_Loom (S : Natural; F : Float) is
      Shuttle_F : constant Float := Clamp ((F - 0.08) / 0.72);
      Forward   : constant Boolean := S mod 2 = 0;
      Done_To   : constant Float := (if Forward then Shuttle_F else 1.0 - Shuttle_F);
      Beat      : constant Float := Clamp ((F - 0.82) / 0.18);
      --  Нить основы — не тоньше полутора пикселей: однопиксельная линия
      --  при дробном растяжении на экране выходит неровной.
      Thread_W  : constant Float := Float'Max (1.5, Cell * 0.4);
      Y, X      : Float;
   begin
      --  Навой и нити основы до опушки.
      Rect (Cloth_X - 20.0, Beam_Y - 14.0, Cloth_X + Float (Threads) * Cell + 20.0, Beam_Y,
            Ink, 0.9);
      for I in 0 .. Threads - 1 loop
         X := Cloth_X + Float (I) * Cell + 1.0;
         declare
            Up : constant Boolean := Lifted (S, I);
            C  : constant Color := (case Warps (I) is
                                      when Track_Warp  => Coral,
                                      when Ribbon_Edge => Ink,
                                      when Plain_Warp  => Warp_C);
            Lift_Px : constant Float := (if Up then -6.0 else 6.0) * (1.0 - Beat);
         begin
            Rect (X, Beam_Y, X + Thread_W, Heddle_Y + Lift_Px, C, 0.45);
            Rect (X, Heddle_Y + Lift_Px, X + Thread_W, Fell_Y, C, (if Up then 0.85 else 0.35));
            Rect (X - 0.5, Heddle_Y + Lift_Px - 1.5, X + 1.5, Heddle_Y + Lift_Px + 1.5,
                  (if Up then Ink else Graphite));
         end;
      end loop;
      Draw (Meta, Cloth_X - 20.0, Beam_Y - 24.0, "НАВОЙ · 360 НИТЕЙ ОСНОВЫ", Smoke,
            Tracking => 0.6);
      Rect (Cloth_X - 24.0, Heddle_Y - 34.0,
            Cloth_X + Type_Faces.Width (Meta, "РЕМИЗКИ: ПОДНЯТЫ НИТИ, ПРОБИТЫЕ В КАРТЕ", 0.6),
            Heddle_Y - 12.0, Paper, 0.92);
      Draw (Meta, Cloth_X - 20.0, Heddle_Y - 18.0, "РЕМИЗКИ: ПОДНЯТЫ НИТИ, ПРОБИТЫЕ В КАРТЕ",
            Smoke, Tracking => 0.6);

      --  Ткань: вытканные ряды сползают вниз, текущий ряд растёт за челноком.
      for R in reverse Integer'Max (0, S - 270) .. S loop
         --  Ткань сходит со станка ровно, на нить за уток, без рывков.
         Y := Fell_Y + (Float (S) - Float (R) - 1.0 + F) * Cell;
         if Y < Cloth_Bottom then
            for I in 0 .. Threads - 1 loop
               declare
                  P : constant Float := (Float (I) + 0.5) / Float (Threads);
               begin
                  if R < S or else (if Forward then P <= Done_To else P >= Done_To) then
                     Draw_Cell (Cloth_X + Float (I) * Cell, Y, Cell, R, I);
                  end if;
               end;
            end loop;
         end if;
      end loop;

      --  Бёрдо прибивает уток к опушке.
      Y := Fell_Y - 16.0 + 12.0 * Beat;
      Rect (Cloth_X - 20.0, Y, Cloth_X + Float (Threads) * Cell + 20.0, Y + 4.0, Ink);
      for I in 0 .. Threads / 6 loop
         Rect (Cloth_X + Float (I) * 6.0 * Cell, Y - 10.0, Cloth_X + Float (I) * 6.0 * Cell + 1.0,
               Y, Ink, 0.6);
      end loop;

      --  Челнок — коралл; тянет уток через зев.
      if Shuttle_F > 0.0 and then Shuttle_F < 1.0 then
         X := Cloth_X - 60.0 + (Float (Threads) * Cell + 120.0) * Done_To;
         Rect (X - 34.0, Fell_Y - 9.0, X + 34.0, Fell_Y + 1.0, Coral);
         Disc (X - 34.0, Fell_Y - 4.0, 5.0, Coral);
         Disc (X + 34.0, Fell_Y - 4.0, 5.0, Coral);
         Rect (X - 18.0, Fell_Y - 6.0, X + 18.0, Fell_Y - 3.0, Paper, 0.7);
      end if;
      if Cloth_Bottom < 1000.0 then
         Rect (Cloth_X - 24.0, Cloth_Bottom - 30.0,
               Cloth_X + Type_Faces.Width (Meta, "ТКАНЬ: РЕЛЬЕФ ПОД ТРАЕКТОРИЕЙ ВЗЛЁТА, ПО СЕРЕДИНЕ — ПАРТИТУРА", 0.6),
               Cloth_Bottom - 6.0, Paper, 0.92);
         Draw (Meta, Cloth_X - 20.0, Cloth_Bottom - 13.0,
               "ТКАНЬ: РЕЛЬЕФ ПОД ТРАЕКТОРИЕЙ ВЗЛЁТА, ПО СЕРЕДИНЕ — ПАРТИТУРА", Smoke, Tracking => 0.6);
      end if;
      Draw_Plane (S, F);
   end Draw_Loom;

   ------------------------------------------------------------------------
   --  Поле 01: колода перфокарт. Дырка — поднятая нить основы.

   procedure Draw_Card (S : Natural; Y0, Alpha : Float) is
      Cols : constant := 36;
      Rows : constant := 10;
      X0   : constant Float := Margin + 4.0;
      Step : constant Float := 16.6;
   begin
      Round_Box (X0 - 14.0, Y0 - 12.0, X0 + Float (Cols) * Step + 4.0,
                 Y0 + Float (Rows) * Step + 4.0, 6.0, Card_C, Alpha => Alpha);
      Round_Box (X0 - 14.0, Y0 - 12.0, X0 + Float (Cols) * Step + 4.0,
                 Y0 + Float (Rows) * Step + 4.0, 6.0, Graphite, Thick => 1.0, Alpha => Alpha);
      for I in 0 .. Threads - 1 loop
         declare
            HX : constant Float := X0 + Float (I mod Cols) * Step + 4.0;
            HY : constant Float := Y0 + Float (I / Cols) * Step + 4.0;
         begin
            if Lifted (S, I) then
               Disc (HX, HY, 4.6,
                     (if Warps (I) = Track_Warp or else Wefts (S, I) = Coral_Weft
                      then Coral else Ink), Alpha);
            else
               Ring (HX, HY, 4.0, 1.0, Iron, Alpha);
            end if;
         end;
      end loop;
   end Draw_Card;

   procedure Draw_Cards (S : Natural; F : Float) is
      Gap : constant Float := 196.0;
   begin
      Draw (Meta, Margin, 112.0, "01 — ПЕРФОКАРТА УТОЧНЫЙ РЯД " & Image (S) & " ИЗ 360", Smoke,
            Tracking => 0.6);
      declare
         Slide : constant Float := Clamp ((F - 0.82) / 0.18);
         E     : constant Float := Slide * Slide * (3.0 - 2.0 * Slide);
      begin
         Draw_Card (S, 150.0 - E * Gap, 1.0 - E);
         if S + 1 < Picks then
            Draw_Card (S + 1, 150.0 + (1.0 - E) * Gap, 0.35 + 0.65 * E);
         end if;
      end;
      Rect (0.0, Bar_Y + 1.0, Column_X, 128.0, Paper);
      Draw (Meta, Margin, 112.0, "01 — ПЕРФОКАРТА УТОЧНЫЙ РЯД " & Image (S) & " ИЗ 360", Smoke,
            Tracking => 0.6);
      Rect (0.0, Split_Y - 40.0, Column_X, Band_Y, Paper);
      H_Line (0.0, Column_X, Split_Y, Graphite);
      declare
         Nt : constant Note := Note_At (S);
         D  : constant Natural := Digit_At (S);
      begin
         Draw (Small, Margin, Split_Y - 16.0,
               (if Nt.Kind = Digit_Step
                then "Цифра " & Image (D) & " сдвигает переплетение на " & Image (D) & " нит."
                elsif Nt.Kind = Chord_Step then "Аккорд знаменателя — стежки-кольца."
                else "Пауза — ткань без стежков."), Smoke);
      end;
   end Draw_Cards;

   ------------------------------------------------------------------------
   --  Поле 02: программа станка — та самая функция переплетения.

   function Program_Line (L : Positive) return String is
   begin
      case L is
         when 1 => return "function Lift (I, S, D : Natural; V : Float)";
         when 2 => return "  return Boolean is";
         when 3 => return "   Twill : constant Natural := (I + S + D) mod 4;";
         when 4 => return "   Satin : constant Natural := (3 * I + S + D) mod 8;";
         when 5 => return "begin";
         when 6 => return "   if V < 0.2 then return Satin = 0;";
         when 7 => return "   elsif V < 0.4 then return Twill = 0;";
         when 8 => return "   elsif V < 0.6 then return Twill < 2;";
         when 9 => return "   elsif V < 0.8 then return Twill /= 0;";
         when 10 => return "   else return Satin /= 0;";
         when 11 => return "   end if;";
         when 12 => return "end Lift;";
         when others => return "";
      end case;
   end Program_Line;

   procedure Draw_Program (S : Natural; F : Float) is
      Active : constant Positive := 6 + Natural (Float'Floor (F * 4.99));
      Y : Float;
   begin
      Draw (Meta, Margin, 428.0, "02 — ПРОГРАММА СТАНКА НА АДЕ", Smoke, Tracking => 0.6);
      for L in 1 .. 12 loop
         Y := 462.0 + Float (L - 1) * 23.0;
         if L = Active then
            Round_Box (Margin + 26.0, Y - 17.0, Column_X - 20.0, Y + 7.0, 4.0, Graphite,
                       Thick => 1.0);
            V_Line (Margin - 12.0, Y - 15.0, Y + 5.0, Coral);
            V_Line (Margin - 11.0, Y - 15.0, Y + 5.0, Coral);
         end if;
         if Program_Line (L)'Length > 0 then
            Draw (Meta, Margin + 8.0, Y - 1.0, Image (L), Iron);
            Draw (Code, Margin + 36.0, Y, Program_Line (L),
                  (if L = Active then Ink elsif L in 1 .. 4 then Smoke else Quiet));
         end if;
      end loop;
      Draw (Code, Margin, 790.0, "S = " & Image (S) & "   D = " & Image (Digit_At (S))
            & "   I = 0 .. 359", Smoke);
   end Draw_Program;

   ------------------------------------------------------------------------
   --  Поле 04: число, которое сейчас на станке ткут.

   procedure Draw_Number (S : Natural; F : Float) is
      Nt   : constant Note := Note_At (S);
      Base : constant Float := 952.0;
      Pen  : Float := Margin;
      Adv  : Float;
   begin
      Draw (Meta, Margin, 862.0, "04 — СЕЙЧАС НА СТАНКЕ ТКУТ", Smoke, Tracking => 0.6);
      if Nt.Kind = Coda then
         Draw (Title, Margin, 950.0, "Последние утки — без стежков: валик отыграл.", Smoke);
         return;
      end if;
      declare
         Num : constant String := Bernoulli.Numerator_Digits (Nt.N);
         Den : constant String := Bernoulli.Denominator_Digits (Nt.N);
         procedure Put (Ch : Character; At_Step : Natural) is
            Played : constant Boolean := S >= At_Step;
            C : constant Color :=
              (if S = At_Step and then Ch /= '/' then Coral elsif Played then Ink else Iron);
            Code_Point : constant Natural := (if Ch = '-' then 16#2212# else Character'Pos (Ch));
         begin
            Draw_Char (Display, Pen, Base, Code_Point, C, 1.0, Adv);
            Pen := Pen + Adv - 0.86;
         end Put;
      begin
         Draw (Display, Pen, Base, "B" & Subscript (Natural (Nt.N)), Ink, 1.0, -0.86);
         Pen := Pen + Type_Faces.Width (Display, "B" & Subscript (Natural (Nt.N)), -0.86) + 30.0;
         Draw (Display, Pen, Base, "=", Iron);
         Pen := Pen + Type_Faces.Width (Display, "=") + 30.0;
         if Bernoulli.Is_Zero (Nt.N) then
            Draw (Display, Pen, Base, "0", Iron);
         else
            if Bernoulli.Is_Negative (Nt.N) then
               Put ('-', Nt.Start);
            end if;
            for I in Num'Range loop
               Put (Num (I), Nt.Start + 1 + (I - Num'First));
            end loop;
            if Den /= "1" then
               Pen := Pen + 10.0;
               Put ('/', Nt.Start);
               Pen := Pen + 10.0;
               for C of Den loop
                  Put (C, Nt.Start);
               end loop;
            end if;
         end if;
      end;
      Draw (Body_Text, Margin, 1030.0,
            "Каждая цифра — коралловый стежок на своей дорожке; дорожек двадцать, как язычков.",
            Smoke);
      pragma Unreferenced (F);
   end Draw_Number;

   ------------------------------------------------------------------------

   procedure Frame_Chrome (S : Natural; Caption : String) is
   begin
      Rect (0.0, 0.0, 1920.0, Bar_Y, Paper);
      Rect (0.0, Bar_Y, Column_X, Band_Y, Paper);
      Rect (0.0, Band_Y, 1920.0, 1080.0, Paper);
      H_Line (0.0, 1920.0, Bar_Y, Graphite);
      H_Line (0.0, 1920.0, Band_Y, Graphite);
      V_Line (Column_X, Bar_Y, Band_Y, Graphite);
      H_Line (0.0, Column_X, Split_Y, Graphite);
      Draw (Title, Margin, 50.0, "Станок Ады Лавлейс", Ink, Tracking => -0.2);
      Draw (Meta, 420.0, 46.0, "ЧИСЛА БЕРНУЛЛИ   ×   ВЗЛЁТ РЕЙСА МОСКВА — КАЗАНЬ", Smoke,
            Tracking => 0.6);
      declare
         Text  : constant String := Caption & " " & Image (S) & " / 360";
         Left  : constant Float := Right_X - Type_Faces.Width (Meta, Text, 0.6) - 46.0;
      begin
         Round_Box (Left, 22.0, Right_X, 54.0, 4.0, Card_C);
         Round_Box (Left, 22.0, Right_X, 54.0, 4.0, Graphite, Thick => 1.0);
         Disc (Left + 17.0, 38.0, 3.5, Coral);
         Draw (Meta, Left + 30.0, 43.0, Text, Smoke, Tracking => 0.6);
      end;
   end Frame_Chrome;

   procedure Draw_Weaving (S : Natural; F : Float) is
   begin
      Use_Layout (Full => False);
      Clear (Paper);
      Draw_Loom (S, F);
      Frame_Chrome (S, "УТОК");
      Draw_Cards (S, F);
      Draw_Program (S, F);
      Draw_Number (S, F);
   end Draw_Weaving;

   --  Плашка с числом на весь экран: цифра, которую сейчас ткут, — коралл.
   procedure Draw_Number_Chip (S : Natural) is
      Nt  : constant Note := Note_At (S);
      Pen : Float := Margin + 18.0;
      Adv : Float;
      Base : constant Float := 1040.0;
   begin
      Round_Box (Margin - 6.0, 986.0, 1180.0, 1062.0, 6.0, Paper, Alpha => 0.94);
      Round_Box (Margin - 6.0, 986.0, 1180.0, 1062.0, 6.0, Graphite, Thick => 1.0);
      Draw (Meta, Margin + 18.0, 1006.0, "СЕЙЧАС НА СТАНКЕ ТКУТ", Smoke, Tracking => 0.6);
      if Nt.Kind = Coda then
         Draw (Title, Pen, Base, "Последние утки — без стежков.", Smoke);
         return;
      end if;
      declare
         Num : constant String := Bernoulli.Numerator_Digits (Nt.N);
         Den : constant String := Bernoulli.Denominator_Digits (Nt.N);
         procedure Put (Ch : Character; At_Step : Natural) is
            C : constant Color :=
              (if S = At_Step and then Ch /= '/' then Coral elsif S >= At_Step then Ink else Iron);
         begin
            Draw_Char (Title, Pen, Base, (if Ch = '-' then 16#2212# else Character'Pos (Ch)),
                       C, 1.0, Adv);
            Pen := Pen + Adv;
         end Put;
      begin
         Draw (Title, Pen, Base, "B" & Subscript (Natural (Nt.N)) & " = ", Ink);
         Pen := Pen + Type_Faces.Width (Title, "B" & Subscript (Natural (Nt.N)) & " = ");
         if Bernoulli.Is_Zero (Nt.N) then
            Draw (Title, Pen, Base, "0 — пауза, ткань без стежков", Iron);
         else
            if Bernoulli.Is_Negative (Nt.N) then
               Put ('-', Nt.Start);
            end if;
            for I in Num'Range loop
               Put (Num (I), Nt.Start + 1 + (I - Num'First));
            end loop;
            if Den /= "1" then
               Put ('/', Nt.Start);
               for C of Den loop
                  Put (C, Nt.Start);
               end loop;
            end if;
         end if;
      end;
   end Draw_Number_Chip;

   procedure Draw_Weaving_Full (S : Natural; F : Float) is
   begin
      Use_Layout (Full => True);
      Clear (Paper);
      Draw_Loom (S, F);
      Rect (0.0, 0.0, 1920.0, Bar_Y, Paper);
      H_Line (0.0, 1920.0, Bar_Y, Graphite);
      Draw (Title, Margin, 50.0, "Станок Ады Лавлейс", Ink, Tracking => -0.2);
      Draw (Meta, 420.0, 46.0, "ЧИСЛА БЕРНУЛЛИ   ×   ВЗЛЁТ РЕЙСА МОСКВА — КАЗАНЬ", Smoke,
            Tracking => 0.6);
      declare
         Text : constant String := "УТОК " & Image (S) & " / 360";
         Left : constant Float := Right_X - Type_Faces.Width (Meta, Text, 0.6) - 46.0;
      begin
         Round_Box (Left, 22.0, Right_X, 54.0, 4.0, Card_C);
         Round_Box (Left, 22.0, Right_X, 54.0, 4.0, Graphite, Thick => 1.0);
         Disc (Left + 17.0, 38.0, 3.5, Coral);
         Draw (Meta, Left + 30.0, 43.0, Text, Smoke, Tracking => 0.6);
      end;
      Draw_Number_Chip (S);
   end Draw_Weaving_Full;

   --  Полотно целиком, клетка Size пикселей, с центром в (CXs, CYs).
   procedure Draw_Cloth (CXs, CYs, Size, Alpha : Float) is
      X0 : constant Float := CXs - Float (Threads) * Size / 2.0;
      Y0 : constant Float := CYs - Float (Picks) * Size / 2.0;
   begin
      for R in 0 .. Picks - 1 loop
         for I in 0 .. Threads - 1 loop
            --  Первый уток — внизу полотна, как оно сходит со станка.
            Draw_Cell (X0 + Float (I) * Size, Y0 + Float (Picks - 1 - R) * Size, Size, R, I, Alpha);
         end loop;
      end loop;
   end Draw_Cloth;

   procedure Caption_Card (X, Y, W : Float; Lines : String; Alpha : Float) is
      Line_No : Natural := 0;
      From    : Positive := Lines'First;
   begin
      Rect (X - 24.0, Y - 60.0, X - 24.0 + W, Y + 170.0, Paper, 0.94 * Alpha);
      Rect (X - 24.0, Y - 60.0, X - 21.0, Y + 170.0, Coral, Alpha);
      for I in Lines'Range loop
         if Lines (I) = '|' or else I = Lines'Last then
            Draw (Title, X, Y + Float (Line_No) * 40.0,
                  Lines (From .. (if Lines (I) = '|' then I - 1 else I)), Ink, Alpha);
            Line_No := Line_No + 1;
            From := I + 1;
         end if;
      end loop;
   end Caption_Card;

   --  Первая минута: камера по очереди показывает части станка крупным планом,
   --  под каждым — что и как здесь вычисляется.

   Explain_Shots : constant := 7;

   function Explain_Line (K, L : Positive) return String is
   begin
      case K * 10 + L is
         when 11 => return "Перфокарта: 360 пробивок — 360 нитей основы.";
         when 12 => return "Пробито — нить поднимается над утком.";
         when 13 => return "Карту пробивает программа на языке Ада.";
         when 21 => return "Ремизки поднимают нити по карте.";
         when 22 => return "Коралловый челнок за полсекунды прокладывает уток —";
         when 23 => return "один шаг взлёта рейса Москва — Казань.";
         when 31 => return "Ткань — карта под самолётом, до 3 км по обе стороны.";
         when 32 => return "Чем выше рельеф, тем плотнее переплетение:";
         when 33 => return "атлас, саржа 1/3, 2/2, 3/1.";
         when 34 => return "Горизонтали через 10 м — нитями основы.";
         when 41 => return "Переплетение выбирает функция Lift:";
         when 42 => return "высота рельефа даёт плотность V,";
         when 43 => return "по V — атлас или саржа.";
         when 44 => return "S — номер утка, I — номер нити.";
         when 51 => return "Число Бернулли на станке ткут по цифрам.";
         when 52 => return "Цифра D сдвигает раппорт переплетения —";
         when 53 => return "узор ткани меняется вместе с числом.";
         when 61 => return "Посередине — партитура: двадцать дорожек,";
         when 62 => return "как двадцать язычков в шкатулке.";
         when 63 => return "Цифры — коралловые стежки, аккорды — кольца,";
         when 64 => return "сильные доли полёта — плотные ряды.";
         when 71 => return "Крыло самолёта — гребёнка:";
         when 72 => return "язычок вспыхивает, когда на станке ткут его стежок.";
         when 73 => return "Коралловая нить по оси — трек.";
         when others => return "";
      end case;
   end Explain_Line;

   type Shot_View is record
      Z, X, Y : Float;
   end record;
   Home : constant Shot_View := (1.0, 960.0, 540.0);

   function Target (K : Positive) return Shot_View is
     (case K is
         when 1 => (2.4, 338.0, 232.0),     --  перфокарта
         when 2 => (2.0, 1310.0, 270.0),    --  ремизки и челнок
         when 3 => (3.4, 980.0, 405.0),     --  ткань крупно
         when 4 => (1.9, 360.0, 600.0),     --  программа
         when 5 => (1.7, 560.0, 930.0),     --  число
         when 6 => (3.0, 1310.0, 470.0),    --  лента партитуры
         when others => (2.6, 1310.0, 330.0));  --  крыло-гребёнка


   --  Планы сменяются наплывом, а не проездом камеры: движение по мелкой
   --  фактуре ткани рябит. Внутри плана — едва заметный наезд.
   procedure Explain (W, Length : Natural; View, Previous : out Shot_View;
                      Blend : out Float; K : out Positive; Alpha : out Float) is
      Shot  : constant Natural := Length / Explain_Shots;
      Local : Natural;
      function Drift (N : Positive; At_Frame : Natural) return Shot_View is
        (Target (N).Z * (1.0 + 0.03 * Float (At_Frame) / Float (Shot)), Target (N).X, Target (N).Y);
   begin
      K := Positive'Min (Explain_Shots, W / Shot + 1);
      Local := W - (K - 1) * Shot;
      View := Drift (K, Local);
      Previous := View;
      Blend := 1.0;
      if Local < 30 then
         Previous := (if K = 1 then Home else Drift (K - 1, Shot - 1));
         Blend := Float (Local) / 30.0;
      elsif K = Explain_Shots and then Local >= Shot - 30 then
         Previous := View;
         View := Home;
         Blend := Float (Local - (Shot - 30)) / 30.0;
      end if;
      Alpha := Clamp ((Float (Local) - 30.0) / 15.0)
        * Clamp ((Float (Shot) - 40.0 - Float (Local)) / 15.0);
   end Explain;

   procedure Draw (Frame : Natural) is
   begin
      if Frame < Opening_Frames then
         Draw_Weaving (0, 0.0);
         Rect (0.0, 0.0, 1920.0, 1080.0, Paper,
               0.86 * Clamp (Float (Opening_Frames - Frame) / 24.0));
         declare
            A : constant Float := Clamp (Float (Frame) / 20.0)
              * Clamp (Float (Opening_Frames - Frame) / 15.0);
         begin
            Caption_Card (Column_X + 60.0, 460.0, 1000.0,
                          "«Аналитическая машина ткёт алгебраические узоры,|"
                          & "как жаккардовый станок ткёт цветы и листья».|"
                          & "Ада Лавлейс, «Примечание A», 1843.|"
                          & "Здесь она ткёт числами Бернулли взлёт рейса Москва — Казань.", A);
         end;
      elsif Frame < Opening_Frames + Weaving_Frames then
         declare
            W : constant Natural := Frame - Opening_Frames;
            S : constant Natural := W / Frames_Per_Pick;
            F : constant Float := Float (W mod Frames_Per_Pick) / Float (Frames_Per_Pick);
            Overview  : constant := 105;            --  3,5 с общий план после цитаты
            Explained : constant := Overview + 2100; --  затем семь крупных планов
            Switch : constant := Explained + 300;   --  10 с весь интерфейс, потом на весь экран
            Dissolve : constant := 45;
         begin
            if W < Overview or else (W >= Explained and then W < Switch) then
               Draw_Weaving (S, F);                 --  весь интерфейс целиком
            elsif W < Switch then
               declare
                  V, P : Shot_View;
                  B    : Float;
                  K    : Positive;
                  A    : Float;
               begin
                  Explain (W - Overview, Explained - Overview, V, P, B, K, A);
                  if B < 1.0 then
                     Set_View (P.Z, P.X, P.Y);
                     Draw_Weaving (S, F);
                     Save;
                  end if;
                  Set_View (V.Z, V.X, V.Y);
                  Draw_Weaving (S, F);
                  Reset_View;
                  if B < 1.0 then
                     Blend_Saved (B);
                  end if;
                  if A > 0.0 then
                     Caption_Card (84.0, 870.0, 1180.0,
                                   Explain_Line (K, 1) & "|" & Explain_Line (K, 2)
                                   & (if Explain_Line (K, 3)'Length > 0 then "|" & Explain_Line (K, 3) else "")
                                   & (if Explain_Line (K, 4)'Length > 0 then "|" & Explain_Line (K, 4) else ""),
                                   A);
                     Draw (Meta, 84.0, 836.0, "КАК ЭТО ВЫЧИСЛЯЕТСЯ · " & Image (K) & " / 7", Smoke, A,
                           Tracking => 0.6);
                  end if;
               end;
            elsif W < Switch + Dissolve then
               Draw_Weaving (S, F);
               Save;
               Draw_Weaving_Full (S, F);
               Blend_Saved (Float (W - Switch) / Float (Dissolve));
            else
               Draw_Weaving_Full (S, F);
            end if;
         end;
      else
         declare
            T  : constant Float := Float (Frame - Opening_Frames - Weaving_Frames) / 30.0;
            --  Наплыв: станок растворяется, проступает полотно целиком.
            Fade : constant Float := Clamp (T / 1.8);
            Final : constant Float := Float (Finale_Frames) / 30.0;
            A    : constant Float := Clamp ((T - 2.0) / 0.8) * Clamp ((Final - T) / 0.6);
         begin
            Draw_Weaving_Full (Picks - 1, Float (Frames_Per_Pick - 1) / Float (Frames_Per_Pick));
            Rect (0.0, Bar_Y + 1.0, 1920.0, 1080.0, Paper, Fade);
            Draw_Cloth (1400.0, 580.0, 2.5, Fade);
            Caption_Card (Margin + 24.0, 330.0, 820.0,
                          "Полотно соткано.|Рельеф под траекторией взлёта|рейса Москва — Казань,|"
                          & "по середине — партитура чисел Бернулли,|"
                          & "по оси — коралловая нить трека.", A);
            Draw (Meta, Margin, 760.0, "ГОТОВОЕ ПОЛОТНО · 360 × 360 НИТЕЙ", Smoke, A,
                  Tracking => 0.6);
            Draw (Title, Margin, 950.0, "«Аналитическая машина ткёт",
                  Ink, A);
            Draw (Title, Margin, 990.0, "алгебраические узоры».", Ink, A);
            Draw (Body_Text, Margin, 1040.0, "Ада Лавлейс, «Примечание A», 1843", Smoke, A);
            --  Последняя секунда перетекает в первый кадр: цикл без скачка.
            if T > Final - 1.0 then
               Save;
               Draw (0);
               Blend_Saved (Clamp (T - (Final - 1.0)));
            end if;
         end;
      end if;
   end Draw;

   ------------------------------------------------------------------------
   --  Кадры для публикаций.

   procedure Draw_Still (S : Natural; F, Zoom, X, Y : Float; Full : Boolean) is
   begin
      Set_View (Zoom, X, Y);
      if Full then
         Draw_Weaving_Full (S, F);
      else
         Draw_Weaving (S, F);
      end if;
      Reset_View;
   end Draw_Still;

   procedure Draw_Finished_Cloth (Size : Float := 2.9) is
   begin
      Clear (Paper);
      Draw_Cloth (960.0, 540.0, Size, 1.0);
   end Draw_Finished_Cloth;

   procedure Draw_Cover is
   begin
      Clear (Paper);
      --  Справа — вытканное полотно, на нём самолёт-гребёнка, как на станке.
      Draw_Cloth (1390.0, 540.0, 2.75, 1.0);
      V_Line (900.0, 60.0, 1020.0, Graphite);
      Draw (Meta, 80.0, 120.0, "ЖАККАРДОВЫЙ СТАНОК НА ЯЗЫКЕ АДА", Smoke, Tracking => 0.8);
      --  Название крупнее кегля атласа: через камеру холста, буквы остаются чёткими.
      declare
         Z : constant Float := 1.45;
      begin
         Set_View (Z, 80.0 + (960.0 - 80.0) / Z, 180.0 + (540.0 - 180.0) / Z);
         Draw (Display, 80.0, 250.0, "Станок", Ink, Tracking => -1.0);
         Draw (Display, 80.0, 338.0, "Ады Лавлейс", Ink, Tracking => -1.0);
         Reset_View;
      end;
      Rect (80.0, 470.0, 220.0, 475.0, Coral);
      Draw (Title, 80.0, 548.0, "Числа Бернулли ×", Ink);
      Draw (Title, 80.0, 592.0, "взлёт рейса Москва — Казань", Ink);
      Draw (Body_Text, 80.0, 840.0, "«Аналитическая машина ткёт алгебраические узоры,", Smoke);
      Draw (Body_Text, 80.0, 874.0, "как жаккардовый станок ткёт цветы и листья».", Smoke);
      Draw (Meta, 80.0, 916.0, "АДА ЛАВЛЕЙС, «ПРИМЕЧАНИЕ A», 1843", Smoke, Tracking => 0.8);
      Draw (Meta, 80.0, 1010.0, "ВИДЕО · 1920 × 1080 · 3:22 · 2026", Iron, Tracking => 0.8);
   end Draw_Cover;

end Loom;
