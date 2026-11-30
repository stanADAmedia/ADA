with Flight;
with Map;
with Waves;
with Ada.Numerics;
with Ada.Numerics.Elementary_Functions;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Bernoulli;
with Canvas;
with Listing;
with Type_Faces;

package body Box is

   use Ada.Numerics.Elementary_Functions;
   use Canvas;
   use Score;
   use Type_Faces;

   subtype Index is Bernoulli.Index;

   --  Палитра: чертёж на тёплой бумаге. Чернила — то, что есть,
   --  тонкие линии — построение, коралл — то, что звучит сейчас.
   Obsidian : constant Color := Hex (16#ECE8E2#);   --  бумага
   Chalk    : constant Color := Hex (16#1C1B19#);   --  чернила
   Smoke    : constant Color := Hex (16#6C675F#);
   Graphite : constant Color := Hex (16#A39D94#);   --  линии вёрстки
   Iron     : constant Color := Hex (16#B7B1A8#);
   Quiet    : constant Color := Hex (16#8E887F#);
   Hair     : constant Color := Hex (16#3A3834#);   --  линии построения
   White    : constant Color := Hex (16#F0503B#);   --  вспышка удара — коралл
   Gold     : constant Color := Hex (16#F0503B#);
   Signal   : constant Color := Hex (16#F0503B#);
   Badge    : constant Color := Hex (16#E4DFD8#);

   --  Сетка кадра.
   Margin   : constant Float := 40.0;
   Bar_Y    : constant Float := 76.0;    --  низ верхней строки
   Band_Y   : constant Float := 820.0;   --  верх нижней полосы
   Column_X : constant Float := 700.0;   --  граница левой колонки
   Split_Y  : constant Float := 392.0;   --  между полями 01 и 02
   Right_X  : constant Float := 1880.0;

   Two_Pi : constant Float := 2.0 * Ada.Numerics.Pi;

   function Clamp (X : Float) return Float is
     (Float'Max (0.0, Float'Min (1.0, X)));

   function Image (N : Natural) return String is
     (Ada.Strings.Fixed.Trim (Natural'Image (N), Ada.Strings.Left));

   function Label (N : Index) return String is
     ("B" & Subscript (Natural (N)));

   ------------------------------------------------------------------------
   --  Время

   function Wrap (X : Float) return Float is
     (X - Float (Degrees) * Float'Floor (X / Float (Degrees)));

   --  Сколько шагов прошло с тех пор, как угол D прошёл гребёнку.
   function Age (D : Degree; Position : Float) return Float is
     (Wrap (Position - Float (D)));


   --  Огибающая удара: мягкая атака, экспоненциальное затухание.
   function Ring_Of (Age_Steps, Tau : Float) return Float is
      T : constant Float := Age_Steps * Seconds_Per_Step;
   begin
      if T > 8.0 * Tau then
         return 0.0;
      end if;
      return Clamp (T / 0.06) * Exp (-T / Tau);
   end Ring_Of;

   --  Что делает программа на данном шаге валика.
   type Moment_Kind is (Silence, Chord_Step, Digit_Step, Breath, Coda);

   type Moment is record
      Kind  : Moment_Kind := Coda;
      N     : Index := 0;
      Digit : Natural := 0;     --  номер цифры числителя, с 1
      Start : Natural := 0;     --  первый шаг фразы
   end record;

   function Moment_At (Step : Natural) return Moment is
   begin
      for N in Index loop
         declare
            Ph    : constant Phrase  := Phrase_Of (N);
            First : constant Natural := Natural (Ph.Start);
            K     : constant Integer := Step - First;
         begin
            if K in 0 .. Ph.Length - 1 then
               if Bernoulli.Is_Zero (N) then
                  return (Silence, N, 0, First);
               elsif K = 0 then
                  return (Chord_Step, N, 0, First);
               elsif K = Ph.Length - 1 then
                  return (Breath, N, 0, First);
               else
                  return (Digit_Step, N, K, First);
               end if;
            end if;
         end;
      end loop;
      return (Kind => Coda, others => <>);
   end Moment_At;

   ------------------------------------------------------------------------
   --  Гребёнка: строй и затухание язычков

   function Height_Of (P : Pitch) return Float is
     (Log (Frequency (P) / Frequency (Pitch'First))
      / Log (Frequency (Pitch'Last) / Frequency (Pitch'First)));

   function Decay  (P : Pitch) return Float is (2.6 - 1.6 * Height_Of (P));
   function Wobble (P : Pitch) return Float is (2.2 + 4.5 * Height_Of (P));

   --  Удар на сильную долю полёта. При наборе высоты акцент получает
   --  верхний регистр, при снижении — нижний.
   function Is_Accent (Step : Natural; P : Pitch) return Boolean is
      S : Flight.Sample renames Flight.Steps (Step mod Degrees);
      use type Flight.Motion;
      Strong : constant Boolean := S.Beat = 1 or else
        (S.Mode = Flight.Left and S.Beat = 4) or else
        (S.Mode = Flight.Right and S.Beat = 3);
   begin
      return Strong and then
        (if S.Mode = Flight.Climb then P in High_Register
         elsif S.Mode = Flight.Descent then P in Low_Register else True);
   end Is_Accent;

   ------------------------------------------------------------------------
   --  Сцена. Полёт и есть валик: вдоль трека лежит лента из двадцати
   --  дорожек, по одной на язычок, и каждый штифт стоит там, где был
   --  самолёт, когда звучала его нота. Крыло самолёта — гребёнка.

   Stage_X0 : constant Float := Column_X + 1.0;
   Stage_Y0 : constant Float := Bar_Y + 1.0;
   Stage_X1 : constant Float := Float (Canvas.Width);
   Stage_Y1 : constant Float := Band_Y;

   Lane_W  : constant Float := 5.0;    --  ширина дорожки
   Reg_Gap : constant Float := 6.0;    --  зазор между регистрами
   Half_W  : constant Float := 9.5 * Lane_W + Reg_Gap / 2.0 + Lane_W / 2.0;

   --  Смещение дорожки от оси трека: верхний регистр — слева по курсу.
   function Offset (P : Pitch) return Float is
     ((Float (P) - 9.5) * Lane_W
      + (if P in High_Register then Reg_Gap / 2.0 else -Reg_Gap / 2.0));

   type Step_Array is array (0 .. Degrees - 1) of Float;
   CX, CY, TX, TY : Step_Array;    --  ось трека и касательная

   procedure Build_Geometry is
      A, B : Natural;
      L    : Float;
   begin
      for S in Step_Array'Range loop
         CX (S) := Flight.Steps (S).Map_X;
         CY (S) := Flight.Steps (S).Map_Y;
      end loop;
      for S in Step_Array'Range loop
         A := Integer'Max (S - 3, 0);
         B := Integer'Min (S + 3, Degrees - 1);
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
   end Build_Geometry;

   --  Точка ленты: шаг S, смещение O от оси.
   function Ribbon_X (S : Natural; O : Float) return Float is (CX (S) + TY (S) * O);
   function Ribbon_Y (S : Natural; O : Float) return Float is (CY (S) - TX (S) * O);

   --  Самолёт между шагами: положение и направление.
   --  До начала оборота (самолёт, проявляющийся на стыке) — точка разбега.
   procedure Locate (Position : Float; X, Y, DX, DY : out Float) is
      Pos : constant Float   := Float'Max (0.0, Position);
      S   : constant Natural := Natural (Float'Floor (Pos)) mod Degrees;
      N   : constant Natural := Natural'Min (S + 1, Degrees - 1);
      F   : constant Float   := Pos - Float'Floor (Pos);
      L : Float;
   begin
      X  := CX (S) + (CX (N) - CX (S)) * F;
      Y  := CY (S) + (CY (N) - CY (S)) * F;
      DX := TX (S) + (TX (N) - TX (S)) * F;
      DY := TY (S) + (TY (N) - TY (S)) * F;
      L  := Float'Max (Sqrt (DX ** 2 + DY ** 2), 1.0e-6);
      DX := DX / L;
      DY := DY / L;
   end Locate;

   --  Длина волны на экране, пикселей: от 72 у нижней ноты до 23 у верхней.
   function Wavelength (P : Pitch) return Float is
     (72.0 * (Frequency (Pitch'First) / Frequency (P)) ** 0.455);

   ------------------------------------------------------------------------
   --  Камера. Сцена — окно на топографический лист; в основной части
   --  камера идёт за самолётом с увеличением.

   Main_Zoom : constant Float := 3.2;
   Screen_CX : constant Float := (Stage_X0 + Stage_X1) / 2.0;
   Screen_CY : constant Float := (Stage_Y0 + Stage_Y1) / 2.0 + 10.0;

   type View is record
      X, Y, Zoom : Float;
   end record;
   Cam : View := (1310.0, 452.0, 1.0);

   function SX (X : Float) return Float is (Screen_CX + (X - Cam.X) * Cam.Zoom);
   function SY (Y : Float) return Float is (Screen_CY + (Y - Cam.Y) * Cam.Zoom);

   --  Мировая рамка кадра сцены.
   function View_X0 return Float is (Cam.X + (Stage_X0 - Screen_CX) / Cam.Zoom);
   function View_X1 return Float is (Cam.X + (Stage_X1 - Screen_CX) / Cam.Zoom);
   function View_Y0 return Float is (Cam.Y + (Stage_Y0 - Screen_CY) / Cam.Zoom);
   function View_Y1 return Float is (Cam.Y + (Stage_Y1 - Screen_CY) / Cam.Zoom);

   function In_View (X0, Y0, X1, Y1 : Float; Pad : Float := 0.0) return Boolean is
     (X1 >= View_X0 - Pad and then X0 <= View_X1 + Pad
      and then Y1 >= View_Y0 - Pad and then Y0 <= View_Y1 + Pad);

   procedure W_Line (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float) is
   begin
      if In_View (Float'Min (X0, X1), Float'Min (Y0, Y1),
                  Float'Max (X0, X1), Float'Max (Y0, Y1)) then
         Line (SX (X0), SY (Y0), SX (X1), SY (Y1), C, Alpha,
               Stage_X0, Stage_Y0, Stage_X1, Stage_Y1);
      end if;
   end W_Line;

   --  Толстая линия из дисков (экранные координаты).
   procedure Stroke (X0, Y0, X1, Y1, R : Float; C : Color; Alpha : Float) is
      L : constant Float := Sqrt ((X1 - X0) ** 2 + (Y1 - Y0) ** 2);
      N : constant Natural := Natural (Float'Max (1.0, Float'Ceiling (L / Float'Max (0.7, R * 0.5))));
   begin
      for J in 0 .. N loop
         Disc (X0 + (X1 - X0) * Float (J) / Float (N),
               Y0 + (Y1 - Y0) * Float (J) / Float (N), R, C, Alpha);
      end loop;
   end Stroke;

   --  То же в координатах листа; толщина тоже в единицах листа.
   procedure W_Stroke (X0, Y0, X1, Y1, R : Float; C : Color; Alpha : Float) is
   begin
      Stroke (SX (X0), SY (Y0), SX (X1), SY (Y1), R * Cam.Zoom, C, Alpha);
   end W_Stroke;

   --  Камера за самолётом: среднее положение на отрезке полёта вокруг
   --  текущего, чуть вперёд по курсу, — без рывков.
   function Follow (Position, Zoom : Float) return View is
      X, Y, DX, DY : Float;
      AX, AY       : Float := 0.0;
   begin
      for K in -8 .. 12 loop
         Locate (Float'Min (359.0, Float'Max (0.0, Position + Float (K))), X, Y, DX, DY);
         AX := AX + X;
         AY := AY + Y;
      end loop;
      return (AX / 21.0, AY / 21.0, Zoom);
   end Follow;

   ------------------------------------------------------------------------
   --  Данные полёта на листе. Таблички с временем, высотой и курсом
   --  стоят вдоль трека и служат препятствиями для волн, как и полоса.

   Tag_W     : constant Float := 50.0;
   Tag_H     : constant Float := 16.0;

   --  Таблички ставятся каждые десять секунд полёта, но только там, где
   --  им хватает места: на медленном разбеге они не налезают друг на друга.
   Tag_Steps : array (1 .. 36) of Natural := [others => 0];
   Tag_Count : Natural := 0;

   function Tag_Step (K : Positive) return Natural is (Tag_Steps (K));

   procedure Tag_Center (K : Positive; X, Y : out Float) is
      S : constant Natural := Tag_Step (K);
      E : constant Float := Half_W + 14.0
        + (Tag_W / 2.0) * abs TY (S) + (Tag_H / 2.0) * abs TX (S);
   begin
      X := Ribbon_X (S, E);
      Y := Ribbon_Y (S, E);
   end Tag_Center;

   function Clock (S : Natural) return String is
      Sec : constant Natural := S / 2;
      Two : constant String := Image (100 + Sec mod 60);
   begin
      return "T+" & Image (Sec / 60) & ":" & Two (2 .. 3);
   end Clock;

   --  Осевая линия полосы: от торца, с которого начинается разбег.
   Runway_X0, Runway_Y0, Runway_X1, Runway_Y1 : Float := 0.0;
   Ready : Boolean := False;

   --  Один раз, после загрузки листа: удары и препятствия для волн.
   procedure Prepare is
      X, Y : Float;
   begin
      for P of Score.Pins loop
         declare
            S : constant Natural := Natural (P.At_Degree);
         begin
            Waves.Add_Strike
              (Ribbon_X (S, Offset (P.Note)), Ribbon_Y (S, Offset (P.Note)),
               Float (S) * Seconds_Per_Step,
               Waves.Speed / (Wavelength (P.Note) / Main_Zoom), Decay (P.Note));
         end;
      end loop;
      for Candidate in 1 .. 17 loop
         declare
            S    : constant Natural := 20 * Candidate;
            Free : Boolean := True;
            OX, OY : Float;
         begin
            Tag_Steps (Tag_Count + 1) := S;
            Tag_Center (Tag_Count + 1, X, Y);
            for K in 1 .. Tag_Count loop
               Tag_Center (K, OX, OY);
               Free := Free and then (abs (X - OX) > Tag_W + 12.0 or else abs (Y - OY) > Tag_H + 12.0);
            end loop;
            if Free then
               Tag_Count := Tag_Count + 1;
            end if;
         end;
      end loop;
      for K in 1 .. Tag_Count loop
         Tag_Center (K, X, Y);
         Waves.Block (X - Tag_W / 2.0, Y - Tag_H / 2.0, X + Tag_W / 2.0, Y + Tag_H / 2.0);
      end loop;
      for L in 1 .. Map.Count loop
         if Map."=" (Map.Kind_Of (L), Map.Runway) then
            Runway_X0 := (Map.X (L, 1) + Map.X (L, 2)) / 2.0;
            Runway_Y0 := (Map.Y (L, 1) + Map.Y (L, 2)) / 2.0;
            Runway_X1 := (Map.X (L, 3) + Map.X (L, 4)) / 2.0;
            Runway_Y1 := (Map.Y (L, 3) + Map.Y (L, 4)) / 2.0;
            for K in 0 .. 200 loop
               declare
                  F  : constant Float := Float (K) / 200.0;
                  BX : constant Float := Runway_X0 + (Runway_X1 - Runway_X0) * F;
                  BY : constant Float := Runway_Y0 + (Runway_Y1 - Runway_Y0) * F;
               begin
                  Waves.Block (BX - 1.0, BY - 1.0, BX + 1.0, BY + 1.0);
               end;
            end loop;
         end if;
      end loop;
      Ready := True;
   end Prepare;

   ------------------------------------------------------------------------
   --  Лист: вода, горизонтали, полоса.

   Water_Tint : constant Color := Hex (16#D3DBD9#);

   procedure Draw_Map is
      X0, Y0, X1, Y1 : Float;
      C : Color;
      A : Float;
   begin
      for L in 1 .. Map.Count loop
         Map.Bounds (L, X0, Y0, X1, Y1);
         if In_View (X0, Y0, X1, Y1) then
            case Map.Kind_Of (L) is
               when Map.Contour       => C := Hair;  A := 0.09;
               when Map.Index_Contour => C := Hair;  A := 0.2;
               when Map.Water_Edge    => C := Hair;  A := 0.42;
               when Map.Runway        => C := Chalk; A := 0.0;
            end case;
            if A > 0.0 then
               for I in 1 .. Map.Points (L) - 1 loop
                  W_Line (Map.X (L, I), Map.Y (L, I), Map.X (L, I + 1), Map.Y (L, I + 1), C, A);
               end loop;
            end if;
         end if;
      end loop;

      --  Полоса 09/27 — чернилами, с подписью.
      W_Stroke (Runway_X0, Runway_Y0, Runway_X1, Runway_Y1, 1.2, Chalk, 0.85);
      if Cam.Zoom >= 1.5 then
         declare
            L  : constant Float := Float'Max (1.0, Sqrt ((Runway_X1 - Runway_X0) ** 2
                                                        + (Runway_Y1 - Runway_Y0) ** 2));
            DX : constant Float := (Runway_X1 - Runway_X0) / L;
            DY : constant Float := (Runway_Y1 - Runway_Y0) / L;
            O  : constant Float := Half_W + 10.0 + 14.0 / Cam.Zoom;
         begin
            --  Справа от направления разбега, за краем ленты.
            Draw (Meta, SX (Runway_X0 + DX * 20.0 - DY * O),
                  SY (Runway_Y0 + DY * 20.0 + DX * O),
                  Flight.Runway_Label, Smoke, Tracking => 0.6);
         end;
      end if;
   end Draw_Map;

   --  Вода и волны — попиксельно, четыре полосы параллельно.
   --  Волна видна линиями нулей поля: где поле меняет знак, проходит
   --  тонкая линия, и чем сильнее волна, тем она темнее.
   procedure Draw_Field (Lens_X, Lens_Y, Lens_R : Float) is
      Y_First : constant Integer := Integer (Stage_Y0);
      Y_Last  : constant Integer := Integer (Stage_Y1) - 1;
      Rows    : constant Integer := (Y_Last - Y_First + 4) / 4;
      Gain    : constant Float := 0.62;

      procedure Band (From, To : Integer) is
         WX, WY, U, GX, GY, G, D, A, Wt, L : Float;
      begin
         for Y in From .. To loop
            WY := Cam.Y + (Float (Y) + 0.5 - Screen_CY) / Cam.Zoom;
            for X in Integer (Stage_X0) .. Integer (Stage_X1) - 1 loop
               WX := Cam.X + (Float (X) + 0.5 - Screen_CX) / Cam.Zoom;
               Wt := Map.Water (WX, WY);
               if Wt > 0.0 then
                  Plot (X, Y, Water_Tint, 0.75 * Wt);
               end if;
               Waves.Sample (WX, WY, U, GX, GY);
               G := Sqrt (GX * GX + GY * GY);
               if G > 1.0e-4 then
                  D := abs U / G * Cam.Zoom;
                  L := Clamp ((Sqrt ((Float (X) - Lens_X) ** 2 + (Float (Y) - Lens_Y) ** 2)
                               - Lens_R) / 60.0);
                  A := Gain * Clamp (1.0 - D / 1.2) * Clamp ((G - 0.004) * 45.0)
                    * (0.3 + 0.7 * L);
                  if A > 0.004 then
                     Plot (X, Y, Signal, A);
                  end if;
               end if;
            end loop;
         end loop;
      end Band;
   begin
      declare
         task type Worker (K : Natural);
         task body Worker is
            From : constant Integer := Y_First + K * Rows;
         begin
            Band (From, Integer'Min (Y_Last, From + Rows - 1));
         end Worker;
         W0 : Worker (0);
         W1 : Worker (1);
         W2 : Worker (2);
         W3 : Worker (3);
      begin
         null;
      end;
   end Draw_Field;

   --  Осциллограф: сорок миллисекунд звука, который сыграла бы гребёнка,
   --  с настоящими частотами язычков. Фазы плывут медленно, без мерцания.
   procedure Draw_Scope (Position : Float; Pins : Pin_Array) is
      Y_C    : constant Float := 797.0;
      Amp    : constant Float := 13.0;
      X0     : constant Float := Column_X + 164.0;
      X1     : constant Float := Right_X;
      Window : constant Float := 0.040;

      type Voice is record
         F, E, Phi : Float;
      end record;
      Voices : array (1 .. 64) of Voice;
      N      : Natural := 0;
      Energy : Float := 0.0;
      T, E, S, Cur, Prev, Edge : Float;
      Ink    : Color;
   begin
      for P of Pins loop
         T := Age (P.At_Degree, Position) * Seconds_Per_Step;
         if T < 12.0 and then N < Voices'Last then
            E := Ring_Of (T / Seconds_Per_Step, Decay (P.Note));
            if E > 0.01 then
               N := N + 1;
               Voices (N) := (Frequency (P.Note), E,
                              (0.5 + 0.08 * Float (P.Note)) * T
                              + 1.7 * Float (P.Note));
               Energy := Energy + E * E;
            end if;
         end if;
      end loop;

      Rect (Stage_X0, Y_C - 22.0, Stage_X1, Band_Y, Obsidian, 0.88);
      Ink := Mix (Iron, Chalk, Clamp (Sqrt (Energy)));
      Draw (Meta, Column_X + 40.0, Y_C + 5.0, "ЗВУК · 40 МС", Smoke, Tracking => 0.6);

      Prev := Y_C;
      for XI in Integer (X0) .. Integer (X1) - 1 loop
         S := 0.0;
         for V of Voices (1 .. N) loop
            S := S + V.E * Sin (Two_Pi * V.F * Window * (Float (XI) - X0) / (X1 - X0)
                                + V.Phi);
         end loop;
         Cur  := Y_C - Amp * Tanh (S);
         Edge := Clamp ((Float (XI) - X0) / 60.0) * Clamp ((X1 - Float (XI)) / 60.0);
         if XI > Integer (X0) then
            Rect (Float (XI), Float'Min (Prev, Cur) - 0.5,
                  Float (XI) + 1.0, Float'Max (Prev, Cur) + 0.5,
                  Ink, 0.4 + 0.5 * Edge);
         end if;
         Prev := Cur;
      end loop;
   end Draw_Scope;

   --  Лента-партитура вдоль трека: края, тактовые черты по сильным долям
   --  полёта, пройденный путь, штифты и подпись звучащего числа.
   procedure Draw_Ribbon (Position : Float; Pins : Pin_Array) is
      A, E, Rad, O : Float;
      C            : Color;
   begin
      for S in 0 .. Degrees - 2 loop
         if In_View (Float'Min (CX (S), CX (S + 1)) - Half_W, Float'Min (CY (S), CY (S + 1)) - Half_W,
                     Float'Max (CX (S), CX (S + 1)) + Half_W, Float'Max (CY (S), CY (S + 1)) + Half_W)
         then
            for Side in 0 .. 1 loop
               O := (if Side = 0 then -Half_W else Half_W);
               W_Line (Ribbon_X (S, O), Ribbon_Y (S, O), Ribbon_X (S + 1, O),
                       Ribbon_Y (S + 1, O), Hair, 0.55);
            end loop;
            if Float (S + 1) <= Position then
               W_Stroke (CX (S), CY (S), CX (S + 1), CY (S + 1), 0.55, Signal, 1.0);
            else
               W_Line (CX (S), CY (S), CX (S + 1), CY (S + 1), Hair, 0.25);
            end if;
            if Flight.Steps (S).Beat = 1 then
               W_Line (Ribbon_X (S, -Half_W), Ribbon_Y (S, -Half_W),
                       Ribbon_X (S, Half_W), Ribbon_Y (S, Half_W), Hair, 0.35);
            end if;
         end if;
      end loop;

      for P of Pins loop
         declare
            S : constant Natural := Natural (P.At_Degree);
            X : constant Float   := Ribbon_X (S, Offset (P.Note));
            Y : constant Float   := Ribbon_Y (S, Offset (P.Note));
         begin
            if In_View (X, Y, X, Y, 8.0) then
               A := Position - Float (S);
               if A >= 0.0 then
                  E := Ring_Of (A, 0.6);
                  C := Mix (Iron, Signal, Clamp (E * 1.4));
               else
                  E := 0.0;
                  C := Chalk;
               end if;
               Rad := (2.1 + 2.6 * E) * Cam.Zoom;
               if P.Kind = Numerator then
                  Disc (SX (X), SY (Y), Rad, C);
               else
                  Ring (SX (X), SY (Y), Rad, Float'Max (1.0, 0.45 * Cam.Zoom), C);
               end if;
            end if;
         end;
      end loop;

      --  Подпись числа, которое звучит сейчас, у начала его фразы.
      declare
         Now  : constant Moment := Moment_At (Natural (Float'Floor (Position)) mod Degrees);
         S    : constant Natural := Now.Start;
         O2   : constant Float := -(Half_W + 8.0 + 16.0 / Cam.Zoom);
         Fade : constant Float := Clamp ((Position - Float (S)) / 0.35);
      begin
         if Now.Kind not in Coda | Silence and then Fade > 0.0 then
            W_Line (Ribbon_X (S, -Half_W), Ribbon_Y (S, -Half_W),
                    Ribbon_X (S, O2 + 4.0 / Cam.Zoom), Ribbon_Y (S, O2 + 4.0 / Cam.Zoom),
                    Hair, 0.6 * Fade);
            Draw ((if Cam.Zoom >= 2.0 then Title else Small),
                  SX (Ribbon_X (S, O2)) - 10.0, SY (Ribbon_Y (S, O2)) + 10.0,
                  Label (Now.N), Chalk, Fade);
            if Natural (Now.N) = 8 then
               Draw (Meta, SX (Ribbon_X (S, O2)) - 10.0, SY (Ribbon_Y (S, O2)) + 34.0,
                     "ПРИМЕЧАНИЕ G, 1843", Smoke, Fade, Tracking => 0.6);
            end if;
         end if;
      end;
   end Draw_Ribbon;

   --  Таблички данных полёта — препятствия для волн.
   procedure Draw_Tags is
      X, Y : Float;
   begin
      for K in 1 .. Tag_Count loop
         Tag_Center (K, X, Y);
         if In_View (X - Tag_W, Y - Tag_H, X + Tag_W, Y + Tag_H) then
            declare
               S  : constant Natural := Tag_Step (K);
               L  : constant Float := SX (X - Tag_W / 2.0);
               T  : constant Float := SY (Y - Tag_H / 2.0);
               R  : constant Float := SX (X + Tag_W / 2.0);
               B  : constant Float := SY (Y + Tag_H / 2.0);
            begin
               W_Line (Ribbon_X (S, Half_W), Ribbon_Y (S, Half_W),
                       Ribbon_X (S, Half_W + 14.0), Ribbon_Y (S, Half_W + 14.0), Hair, 0.6);
               Rect (L, T, R, B, Obsidian, 0.96);
               Rect (L, T, R, T + 1.0, Hair, 0.7);
               Rect (L, B - 1.0, R, B, Hair, 0.7);
               Rect (L, T, L + 1.0, B, Hair, 0.7);
               Rect (R - 1.0, T, R, B, Hair, 0.7);
               Rect (L, T, L + 3.0, B, Signal);
               if Cam.Zoom >= 2.4 then
                  Draw (Meta, L + 12.0, T + 20.0, Flight.Tag & "  " & Clock (S),
                        Smoke, Tracking => 0.4);
                  Draw (Meta, L + 12.0, T + 40.0,
                        Image (Flight.Steps (S).Feet) & " FT · "
                        & Image (Flight.Steps (S).Track) & "°", Chalk, Tracking => 0.4);
               end if;
            end;
         end if;
      end loop;
   end Draw_Tags;

   --  Самолёт. Крыло лежит поперёк ленты и служит гребёнкой: двадцать
   --  язычков, каждый вспыхивает и дрожит, когда его задевает штифт.
   procedure Draw_Plane (Position : Float; Pins : Pin_Array) is
      X, Y, DX, DY : Float;
      NX, NY       : Float;
      Last_Age : array (Pitch) of Float := [others => Float'Last];
      A, E, T, Amp, O : Float;
      Span : constant Float := Half_W + 8.0;
      PX, PY : Float;
   begin
      Locate (Position, X, Y, DX, DY);
      NX := DY;
      NY := -DX;
      PX := SX (X);
      PY := SY (Y);

      for P of Pins loop
         A := Age (P.At_Degree, Position);
         if A < Last_Age (P.Note) then
            Last_Age (P.Note) := A;
         end if;
      end loop;

      --  Построение через самолёт: крест и линия курса во всю сцену.
      H_Line (Stage_X0, Stage_X1, Float'Floor (PY), Hair, 0.16);
      V_Line (Float'Floor (PX), Stage_Y0, Stage_Y1, Hair, 0.16);
      Line (PX - 4000.0 * DX, PY - 4000.0 * DY, PX + 4000.0 * DX, PY + 4000.0 * DY,
            Hair, 0.4, Stage_X0, Stage_Y0, Stage_X1, Stage_Y1);
      Circle (PX, PY, (Span + 22.0) * Cam.Zoom, Signal, 0.55,
              Stage_X0, Stage_Y0, Stage_X1, Stage_Y1);

      --  Крыло-гребёнка.
      W_Stroke (X - NX * Span, Y - NY * Span, X + NX * Span, Y + NY * Span, 0.45, Chalk, 1.0);
      for P in Pitch loop
         T   := Last_Age (P) * Seconds_Per_Step;
         E   := Ring_Of (Last_Age (P), Decay (P));
         Amp := 1.2 * E * Sin (Two_Pi * Wobble (P) * T);
         O   := Offset (P);
         W_Stroke (X + NX * O - DX * (4.0 + Amp), Y + NY * O - DY * (4.0 + Amp),
                   X + NX * O + DX * (4.0 - Amp), Y + NY * O + DY * (4.0 - Amp),
                   0.35 + 0.35 * E,
                   Mix (Quiet, (if Is_Accent (Natural (Float'Floor (Wrap
                          (Position - Float'Min (Last_Age (P), Float (Degrees)))))
                          mod Degrees, P) then Signal else Chalk), E),
                   1.0);
      end loop;

      --  Корпус, нос, стреловидные консоли и оперение — коралл.
      W_Stroke (X - DX * 46.0, Y - DY * 46.0, X + DX * 44.0, Y + DY * 44.0, 1.6, Signal, 1.0);
      W_Stroke (X + DX * 44.0, Y + DY * 44.0, X + DX * 52.0, Y + DY * 52.0, 0.9, Signal, 1.0);
      for Side in 0 .. 1 loop
         declare
            K : constant Float := (if Side = 0 then -1.0 else 1.0);
         begin
            W_Stroke (X + DX * 10.0, Y + DY * 10.0,
                      X + K * NX * (Span - 4.0) - DX * 16.0,
                      Y + K * NY * (Span - 4.0) - DY * 16.0, 1.0, Signal, 1.0);
            W_Stroke (X - DX * 36.0, Y - DY * 36.0,
                      X + K * NX * 20.0 - DX * 46.0,
                      Y + K * NY * 20.0 - DY * 46.0, 0.8, Signal, 1.0);
         end;
      end loop;
   end Draw_Plane;

   --  Сцена целиком.
   procedure Draw_Stage (Position : Float) is
      Pins : constant Pin_Array := Score.Pins;
      X, Y, DX, DY : Float;
   begin
      if not Ready then
         Prepare;
      end if;
      Waves.Advance (Float'Max (0.0, Position) * Seconds_Per_Step);
      Locate (Position, X, Y, DX, DY);
      Draw_Field (SX (X), SY (Y), (Half_W + 30.0) * Cam.Zoom);
      Draw_Map;
      Draw_Ribbon (Position, Pins);
      Draw_Tags;
      Draw_Plane (Position, Pins);

      --  Подписи сцены на полосе бумаги.
      Rect (Stage_X0, Stage_Y0, Stage_X1, 128.0, Obsidian, 0.88);
      Draw (Meta, Column_X + 40.0, 112.0, "03 — ПОЛЁТ И ЕСТЬ ВАЛИК", Smoke,
            Tracking => 0.6);
      declare
         LX : Float := Right_X - Type_Faces.Width (Meta, "ЗНАМЕНАТЕЛЬ — АККОРД", 0.6);
      begin
         Draw (Meta, LX, 112.0, "ЗНАМЕНАТЕЛЬ — АККОРД", Smoke, Tracking => 0.6);
         Ring (LX - 14.0, 107.0, 5.0, 1.4, Chalk);
         LX := LX - 40.0 - Type_Faces.Width (Meta, "ЧИСЛИТЕЛЬ — МЕЛОДИЯ", 0.6);
         Draw (Meta, LX, 112.0, "ЧИСЛИТЕЛЬ — МЕЛОДИЯ", Smoke, Tracking => 0.6);
         Disc (LX - 14.0, 107.0, 5.5, Chalk);
         LX := LX - 40.0 - Type_Faces.Width (Meta, "КРЫЛО — ГРЕБЁНКА", 0.6);
         Draw (Meta, LX, 112.0, "КРЫЛО — ГРЕБЁНКА", Smoke, Tracking => 0.6);
         Rect (LX - 22.0, 106.0, LX - 6.0, 108.0, Chalk);
      end;
      Draw_Scope (Position, Pins);
   end Draw_Stage;

   ------------------------------------------------------------------------
   --  Поле 01: полёт, который задаёт размер

   procedure Draw_Flight_Panel (Step : Natural) is
      S : Flight.Sample renames Flight.Steps (Step);
      Label : constant String := (case S.Mode is
         when Flight.Level => "Прямой участок",
         when Flight.Climb => "Набор высоты",
         when Flight.Descent => "Снижение",
         when Flight.Left => "Левый разворот",
         when Flight.Right => "Правый разворот");
      Grouping : constant String := (case S.Mode is
         when Flight.Left => "   3 + 2", when Flight.Right => "   2 + 3",
         when others => "");
      Feet : constant String := Image (S.Feet) & " футов";
      PX   : constant Float  := Margin + Type_Faces.Width (Small, Feet) + 34.0;
      PY   : constant Float  := 290.0;
   begin
      Draw (Meta, Margin, 112.0, "01 — " & Flight.Callsign & "   " & Flight.Route,
            Smoke, Tracking => 0.6);
      Draw (Title, Margin, 163.0, Label, Chalk);
      Draw (Title, Margin, 213.0, Image (S.Meter) & "/4" & Grouping, Chalk);
      for I in 1 .. S.Meter loop
         Disc (Margin + 8.0 + Float (I - 1) * 34.0, 246.0,
               (if I = S.Beat then 8.0 else 4.0),
               (if I = S.Beat then Signal else Smoke));
      end loop;
      Draw (Small, Margin, 296.0, Feet, Chalk);
      Sector (PX, PY, 14.0, 0.0, Float (S.Track), Iron, 0.8);
      Circle (PX, PY, 14.0, Hair, 0.7);
      V_Line (PX, PY - 20.0, PY, Hair, 0.7);
      Line (PX, PY, PX + 20.0 * Sin (Float (S.Track), 360.0),
            PY - 20.0 * Cos (Float (S.Track), 360.0), Hair, 0.9);
      Draw (Small, PX + 26.0, 296.0, Image (S.Track) & "°", Chalk);
      Draw (Meta, PX + 32.0 + Type_Faces.Width (Small, Image (S.Track) & "°"),
            294.0, "ПУТЕВОЙ УГОЛ", Smoke, Tracking => 0.6);
      Draw (Meta, Margin, 340.0, Flight.Date & "   ·   " & Flight.Source,
            Smoke, Tracking => 0.6);
      Draw (Small, Margin, 372.0, "Числа Бернулли задают ноты, полёт — размер.", Smoke);
   end Draw_Flight_Panel;

   ------------------------------------------------------------------------
   --  Поле 02: программа

   procedure Draw_Program (Now : Moment; Step : Natural) is
      Code_X  : constant Float := Margin + 36.0;
      First_Y : constant Float := 462.0;
      Line_H  : constant Float := 23.0;
      Active  : Listing.Line_Number;
      Outer   : Listing.Line_Number;
      Y       : Float;
      C       : Color;
   begin
      Draw (Meta, Margin, 428.0, "02 — ПРОГРАММА НА АДЕ", Smoke, Tracking => 0.6);

      case Now.Kind is
         when Silence    => Active := Listing.Rest_Zero;   Outer := Listing.Loop_Head;
         when Chord_Step => Active := Listing.Chord_Line;  Outer := Listing.Loop_Head;
         when Digit_Step => Active := Listing.Strike_Line; Outer := Listing.Digits_Head;
         when Breath     => Active := Listing.Breath_Line; Outer := Listing.Loop_Head;
         when Coda       => Active := Listing.Loop_End;    Outer := Listing.Loop_Head;
      end case;

      for L in Listing.Line_Number loop
         Y := First_Y + Float (L - 1) * Line_H;
         if L = Active then
            Round_Box (Code_X - 10.0, Y - 17.0, Column_X - 20.0, Y + 7.0, 4.0,
                       Graphite, Thick => 1.0);
            V_Line (Margin - 12.0, Y - 15.0, Y + 5.0, Gold);
            V_Line (Margin - 11.0, Y - 15.0, Y + 5.0, Gold);
            C := Chalk;
         elsif L = Outer or else L = Listing.Loop_Head then
            C := Smoke;
         else
            C := Quiet;
         end if;
         if Listing.Line (L)'Length > 0 then
            Draw (Meta, Margin + 8.0, Y - 1.0, Image (L), Iron);
            Draw (Code, Code_X, Y, Listing.Line (L), C);
         end if;
      end loop;

      --  Значения переменных в этот момент.
      declare
         Y_W : constant Float := 790.0;
         X   : Float := Margin;

         procedure Watch (Name, Value : String) is
         begin
            Draw (Code, X, Y_W, Name, Smoke);
            X := X + Type_Faces.Width (Code, Name) + 10.0;
            Draw (Code, X, Y_W, Value, Chalk);
            X := X + Type_Faces.Width (Code, Value) + 28.0;
         end Watch;

         Num : constant String := Bernoulli.Numerator_Digits (Now.N);
      begin
         if Now.Kind = Coda then
            Watch ("N =", "—");
         else
            Watch ("N =", Image (Natural (Now.N)));
         end if;
         if Now.Kind = Digit_Step then
            declare
               D : constant Character := Num (Num'First + Now.Digit - 1);
            begin
               Watch ("D =", "'" & D & "'");
               Watch ("To_Pitch =", Image (Natural (To_Pitch (D, High (Now.N)))));
            end;
         elsif Now.Kind = Chord_Step then
            declare
               Den : constant String := Bernoulli.Denominator_Digits (Now.N);
            begin
               if Den /= "1" then
                  Watch ("Notes =", '"' & Den & '"');
               end if;
            end;
         end if;
         Watch ("Cursor =", Image (Step));
      end;
   end Draw_Program;

   ------------------------------------------------------------------------
   --  Верхняя строка

   procedure Draw_Top (Step : Natural) is
      Text  : constant String := "ВАЛИК " & Image (Step) & " / 360";
      Right : constant Float  := Right_X;
      Left  : constant Float  := Right - Type_Faces.Width (Meta, Text, 0.6) - 46.0;
   begin
      Draw (Title, Margin, 50.0, "Шкатулка Лавлейс", Chalk, Tracking => -0.2);
      Draw (Meta, 420.0, 46.0,
            "ЧИСЛА БЕРНУЛЛИ   ×   ТРАЕКТОРИЯ ПОЛЁТА",
            Smoke, Tracking => 0.6);
      Round_Box (Left, 22.0, Right, 54.0, 4.0, Badge);
      Round_Box (Left, 22.0, Right, 54.0, 4.0, Graphite, Thick => 1.0);
      Disc (Left + 17.0, 38.0, 3.5, Signal);
      Draw (Meta, Left + 30.0, 43.0, Text, Smoke, Tracking => 0.6);
   end Draw_Top;

   ------------------------------------------------------------------------
   --  Поле 04: число, которое звучит сейчас

   function Factors (Value : Positive) return String is
      V : Positive := Value;
      P : Positive := 2;
      R : Ada.Strings.Unbounded.Unbounded_String;
      use Ada.Strings.Unbounded;
   begin
      while V > 1 loop
         if V mod P = 0 then
            if Length (R) > 0 then
               Append (R, " · ");
            end if;
            Append (R, Image (P));
            while V mod P = 0 loop
               V := V / P;
            end loop;
         end if;
         P := P + 1;
      end loop;
      return To_String (R);
   end Factors;

   function Fact (Now : Moment) return String is
   begin
      case Now.Kind is
         when Coda =>
            return "Оборот завершён. Валик возвращается к B₀.";
         when Silence =>
            return "Все нечётные числа Бернулли после B₁ равны нулю. "
              & "На валике — пауза.";
         when others =>
            null;
      end case;
      case Natural (Now.N) is
         when 0 =>
            return "B₀ = 1. С него начинается каждый оборот валика.";
         when 1 =>
            return "B₁ — единственное нечётное число Бернулли, не равное нулю.";
         when 8 =>
            return "Это число Лавлейс вычисляла в «Примечании G»; "
              & "в её нумерации оно — B₇.";
         when others =>
            declare
               Den : constant String := Bernoulli.Denominator_Digits (Now.N);
            begin
               return "Знаменатель " & Den & " = "
                 & Factors (Positive'Value (Den))
                 & " — простые p, для которых p − 1 делит "
                 & Image (Natural (Now.N)) & ".";
            end;
      end case;
   end Fact;

   procedure Draw_Now (Now : Moment; Position : Float) is
      Base  : constant Float := 952.0;
      Track : constant Float := -0.86;
      Alpha : constant Float :=
        (if Now.Kind = Coda
         then Clamp (1.0 - (Position - Float (Coda_Start)) / 0.6)
         else Clamp ((Position - Float (Now.Start)) / 0.35));
      Pen   : Float := Margin;
      Adv   : Float;

      --  Знак числа: ещё не сыгран — железо, сыгран — мел,
      --  звучит — белый с золотой чертой.
      procedure Put (Ch : Character; At_Step : Natural; Lit : Boolean := True) is
         Played : constant Boolean := Position >= Float (At_Step);
         E      : constant Float :=
           (if Lit and Played then Ring_Of (Position - Float (At_Step), 0.9)
            else 0.0);
         C      : constant Color :=
           Mix ((if Played then Chalk else Iron), White, Clamp ((E - 0.2) / 0.45));
         Code   : constant Natural :=
           (if Ch = '-' then 16#2212# else Character'Pos (Ch));
      begin
         Draw_Char (Display, Pen, Base, Code, C, Alpha, Adv);
         if E > 0.35 then
            Rect (Pen + 2.0, Base + 16.0, Pen + Adv - 2.0, Base + 18.0, Gold,
                  Alpha * (E - 0.35) / 0.65);
         end if;
         Pen := Pen + Adv + Track;
      end Put;
   begin
      Draw (Meta, Margin, 862.0, "04 — СЕЙЧАС ЗВУЧИТ", Smoke, Tracking => 0.6);
      if Now.Kind = Coda and then Alpha <= 0.0 then
         --  Пауза перед новым оборотом. Слова Лавлейс из «Примечания A».
         declare
            Q : constant Float :=
              Clamp ((Position - Float (Coda_Start) - 0.8) / 1.2)
              * Clamp ((Float (Degrees) - Position) / 0.8);
         begin
            Draw (Title, Margin, 950.0,
                  "«…машина могла бы сочинять музыкальные пьесы "
                  & "любой сложности и протяжённости»", Chalk, Q);
            Draw (Body_Text, Margin, 1030.0,
                  "Ада Лавлейс, «Примечание A», 1843", Smoke, Q);
         end;
         return;
      end if;

      declare
         N     : constant Index  := Now.N;
         Num   : constant String := Bernoulli.Numerator_Digits (N);
         Den   : constant String := Bernoulli.Denominator_Digits (N);
         First : constant Natural := Now.Start;
      begin
         if not Bernoulli.Is_Zero (N) then
            Draw_Right (Meta, Right_X, 862.0,
                        "ЦИФР В ЧИСЛИТЕЛЕ: " & Image (Num'Length)
                        & " · В ЗНАМЕНАТЕЛЕ: " & Image (Den'Length),
                        Smoke, Alpha, Tracking => 0.6);
         end if;

         Draw (Display, Pen, Base, Label (N), Chalk, Alpha, Track);
         Pen := Pen + Type_Faces.Width (Display, Label (N), Track) + 30.0;
         Draw (Display, Pen, Base, "=", Iron, Alpha);
         Pen := Pen + Type_Faces.Width (Display, "=") + 30.0;

         if Bernoulli.Is_Zero (N) then
            Draw (Display, Pen, Base, "0", Iron, Alpha);
         else
            if Bernoulli.Is_Negative (N) then
               Put ('-', First, Lit => False);
            end if;
            for I in Num'Range loop
               Put (Num (I), First + 1 + (I - Num'First));
            end loop;
            if Den /= "1" then
               Pen := Pen + 10.0;
               Put ('/', First, Lit => False);
               Pen := Pen + 10.0;
               for C of Den loop
                  Put (C, First);
               end loop;
            end if;
         end if;
      end;
      Draw (Body_Text, Margin, 1030.0, Fact (Now), Smoke, Alpha);
   end Draw_Now;

   ------------------------------------------------------------------------

   ------------------------------------------------------------------------
   --  Кадр: сцена под камерой, поверх — поля на бумаге.

   type Region is (Nothing, Everything, Number_Band, Program_Field, Flight_Field, Stage);

   procedure Compose (Position : Float; V : View) is
      Step : constant Natural := Natural (Float'Floor (Float'Max (0.0, Position))) mod Degrees;
      Now  : constant Moment  := Moment_At (Step);
   begin
      Clear (Obsidian);
      Cam := V;
      Draw_Stage (Position);

      Rect (0.0, 0.0, Float (Canvas.Width), Bar_Y, Obsidian);
      Rect (0.0, Bar_Y, Column_X, Band_Y, Obsidian);
      Rect (0.0, Band_Y, Float (Canvas.Width), Float (Canvas.Height), Obsidian);

      --  Каркас: линия и есть вёрстка.
      H_Line (0.0, Float (Canvas.Width), Bar_Y, Graphite);
      H_Line (0.0, Float (Canvas.Width), Band_Y, Graphite);
      V_Line (Column_X, Bar_Y, Band_Y, Graphite);
      H_Line (0.0, Column_X, Split_Y, Graphite);

      Draw_Flight_Panel (Step);
      Draw_Program (Now, Step);
      Draw_Top (Step);
      Draw_Now (Now, Position);
   end Compose;

   procedure Draw (Angle : Degree; Fraction : Float) is
      Position : constant Float := Float (Angle) + Fraction;
   begin
      Compose (Position, Follow (Position, Main_Zoom));
   end Draw;

   ------------------------------------------------------------------------
   --  Первая минута: рассказ склейкой планов из этого же полёта,
   --  потом камера находит самолёт у начала полосы.

   Shots        : constant := 9;
   Shot_Seconds : constant Float := 60.0 / Float (Shots);

   function Caption (K : Positive; L : Positive) return String is
   begin
      case K * 10 + L is
         when 11 => return "Есть языки, о которых давно не говорят.";
         when 12 => return "Аде больше сорока лет, но она до сих пор";
         when 13 => return "ведёт самолёты, поезда и диспетчерские.";
         when 14 => return "Мы проходим мимо неё каждый день.";
         when 21 => return "Шереметьево. Рейс Москва — Казань";
         when 22 => return "в начале полосы 06.";
         when 23 => return "Взлёт — реконструкция по рельефу";
         when 24 => return "и курсу на Казань.";
         when 31 => return "1843 год. Ада Лавлейс пишет программу";
         when 32 => return "для вычисления чисел Бернулли —";
         when 33 => return "первую опубликованную программу.";
         when 34 => return "Это число — из её «Примечания G».";
         when 41 => return "Её именем назван язык Ада.";
         when 42 => return "На нём написана эта шкатулка:";
         when 43 => return "цикл набивает валик цифрами чисел.";
         when 51 => return "Каждая цифра — штифт.";
         when 52 => return "Двадцать дорожек — двадцать язычков.";
         when 53 => return "Знаменатель звучит аккордом,";
         when 54 => return "числитель — мелодией.";
         when 61 => return "Валик — это сам полёт.";
         when 62 => return "Он задаёт размер: прямо — 4/4,";
         when 63 => return "набор высоты — 3/4, разворот — 5/4.";
         when 71 => return "Крыло — гребёнка.";
         when 72 => return "Штифт задевает язычок —";
         when 73 => return "и звучит нота.";
         when 81 => return "Звука нет, но он виден.";
         when 82 => return "Волны расходятся по карте";
         when 83 => return "и отражаются от данных полёта.";
         when 91 => return "Три минуты взлёта.";
         when 92 => return "Пятьдесят чисел Бернулли.";
         when 93 => return "Одна программа на Аде.";
         when others => return "";
      end case;
   end Caption;

   procedure Spotlight (R : Region) is
      X0, Y0, X1, Y1 : Float;
      Dim : constant Float := 0.8;
   begin
      case R is
         when Nothing       =>
            Rect (0.0, 0.0, 1920.0, 1080.0, Obsidian, 0.86);
            return;
         when Everything    => return;
         when Number_Band   => X0 := 0.0;      Y0 := Band_Y;  X1 := 1920.0;   Y1 := 1080.0;
         when Program_Field => X0 := 0.0;      Y0 := Split_Y; X1 := Column_X; Y1 := Band_Y;
         when Flight_Field  => X0 := 0.0;      Y0 := Bar_Y;   X1 := Column_X; Y1 := Split_Y;
         when Stage         => X0 := Column_X; Y0 := Bar_Y;   X1 := 1920.0;   Y1 := Band_Y;
      end case;
      Rect (0.0, 0.0, 1920.0, Y0, Obsidian, Dim);
      Rect (0.0, Y1, 1920.0, 1080.0, Obsidian, Dim);
      Rect (0.0, Y0, X0, Y1, Obsidian, Dim);
      Rect (X1, Y0, 1920.0, Y1, Obsidian, Dim);
   end Spotlight;

   procedure Draw_Intro (Frame : Natural) is
      T     : constant Float := Float (Frame) / 30.0;
      K     : constant Positive := Positive'Min (Shots, Natural (Float'Floor (T / Shot_Seconds)) + 1);
      Local : constant Float := T - Float (K - 1) * Shot_Seconds;
      E     : constant Float := Local / Shot_Seconds;
      Smooth : constant Float := E * E * (3.0 - 2.0 * E);
      B8    : constant Float := Float (Phrase_Of (8).Start);
      Position : Float;
      V     : View;
      Spot  : Region;
      Over_Stage : Boolean;          --  подпись поверх сцены или поверх левой колонки
      Alpha : Float;
      Wide  : constant View := (1310.0, 452.0, 1.0);
   begin
      case K - 1 is
         when 0 =>
            Position := 0.0;
            V := (Wide.X, Wide.Y, 0.9 + 0.05 * Smooth);
            Spot := Nothing;     Over_Stage := True;
         when 1 =>
            Position := 0.0;
            V := (Wide.X, Wide.Y, 0.95 + 0.1 * Smooth);
            Spot := Everything;  Over_Stage := False;
         when 2 =>
            Position := B8 - 0.6 + 0.45 * Local;
            V := Follow (Position, Main_Zoom);
            Spot := Number_Band; Over_Stage := True;
         when 3 =>
            Position := 96.0 + 2.0 * Local;
            V := Follow (Position, Main_Zoom);
            Spot := Program_Field; Over_Stage := True;
         when 4 =>
            Position := 128.0 + 1.0 * Local;
            V := (Ribbon_X (150, 0.0), Ribbon_Y (150, 0.0), 5.0 + 0.6 * Smooth);
            Spot := Stage;       Over_Stage := False;
         when 5 =>
            Position := 160.0 + 2.0 * Local;
            V := Follow (Position, 2.2);
            Spot := Flight_Field; Over_Stage := True;
         when 6 =>
            Position := 204.0 + 1.0 * Local;
            V := Follow (Position, 6.5);
            Spot := Stage;       Over_Stage := False;
         when 7 =>
            Position := 246.0 + 2.0 * Local;
            V := Follow (Position, 1.7);
            Spot := Stage;       Over_Stage := False;
         when others =>
            Position := 0.0;
            declare
               F : constant View := Follow (0.0, Main_Zoom);
            begin
               V := (Wide.X + (F.X - Wide.X) * Smooth, Wide.Y + (F.Y - Wide.Y) * Smooth,
                     Exp (Log (1.05) + (Log (Main_Zoom) - Log (1.05)) * Smooth));
            end;
            Spot := Everything;  Over_Stage := False;
      end case;

      Compose (Position, V);
      Spotlight (Spot);

      --  Подпись: проявляется за полсекунды; в последнем плане уходит,
      --  и камера передаёт самолёт основной части.
      Alpha := Clamp (Local / 0.5)
        * (if K = Shots then Clamp ((Shot_Seconds - 1.2 - Local) / 1.0) else 1.0);
      declare
         X  : constant Float := (if Over_Stage then Column_X + 60.0 else Margin);
         Y  : constant Float := (if Over_Stage then 470.0 else 470.0);
         W  : constant Float := (if Over_Stage then 900.0 else 640.0);
      begin
         Rect (X - 20.0, Y - 70.0, X - 20.0 + W, Y + 150.0, Obsidian, 0.9 * Alpha);
         Rect (X - 20.0, Y - 70.0, X - 17.0, Y + 150.0, Signal, Alpha);
         Draw (Meta, X, Y - 40.0, "0" & Image (K) & " / 09", Smoke, Alpha, Tracking => 0.6);
         for L in 1 .. 4 loop
            Draw (Title, X, Y + Float (L - 1) * 40.0, Caption (K, L), Chalk, Alpha);
         end loop;
      end;
   end Draw_Intro;

begin
   Build_Geometry;
end Box;
