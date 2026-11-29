with Flight;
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
   Carbon   : constant Color := Hex (16#E1DCD4#);   --  основание гребёнки
   Chalk    : constant Color := Hex (16#1C1B19#);   --  чернила
   Smoke    : constant Color := Hex (16#6C675F#);
   Graphite : constant Color := Hex (16#A39D94#);   --  линии вёрстки
   Iron     : constant Color := Hex (16#B7B1A8#);
   Quiet    : constant Color := Hex (16#8E887F#);
   Faint    : constant Color := Hex (16#DBD5CC#);   --  сетка валика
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

   --  Гребёнка и валик.
   Plate_X    : constant Float := 740.0;
   Comb_X     : constant Float := 1080.0;  --  линия касания штифта и язычка
   Step_W     : constant Float := 46.0;
   Roll_Right : constant Float := Right_X;
   Top        : constant Float := 178.0;
   Row_H      : constant Float := 29.0;
   Gap        : constant Float := 14.0;
   Tooth_Max  : constant Float := 280.0;
   Tooth_Half : constant Float := 7.0;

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

   --  Расстояние до гребёнки в шагах; отрицательное — только что прошёл.
   function Ahead (D : Degree; Position : Float) return Float is
      A : constant Float := Age (D, Position);
   begin
      return (if A < 2.0 then -A else Float (Degrees) - A);
   end Ahead;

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
   --  Гребёнка

   --  Строки стоят на целых пикселях: волосяные линии не размываются.
   function Row_Y (P : Pitch) return Float is
     (Float'Floor (Top + Float (Pitch'Last - P) * Row_H + Row_H / 2.0
      + (if P in Low_Register then Gap else 0.0)));

   Bottom : constant Float := Row_Y (Pitch'First) + Row_H / 2.0;

   function Height_Of (P : Pitch) return Float is
     (Log (Frequency (P) / Frequency (Pitch'First))
      / Log (Frequency (Pitch'Last) / Frequency (Pitch'First)));

   --  Длина язычка обратно пропорциональна корню из частоты.
   function Tooth_Length (P : Pitch) return Float is
     (Float'Rounding (Tooth_Max * Sqrt (Frequency (Pitch'First) / Frequency (P))));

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
   --  Звук, которого нет. Каждый удар отправляет по валику волну:
   --  язычок дрожит и затухает, и то, как он дрожал секунду назад,
   --  видно на расстоянии одной секунды пути. Низкие ноты — редкие
   --  широкие гребни, высокие — частые и короткие. Скорость у всех одна.

   Wave_Speed   : constant := 240.0;   --  пикселей в секунду
   Wave_Life    : constant := 6.0;     --  секунд
   Wave_Gain    : constant := 0.62;
   Profile_Step : constant := 0.25;    --  пикселя

   Wave_X0 : constant Integer := Integer (Comb_X);
   Wave_X1 : constant Integer := Integer (Roll_Right) - 1;
   Wave_Y0 : constant Integer := Integer (Top) - 60;
   Wave_Y1 : constant Integer := Integer (Bottom) + 1;

   type Field is array (Wave_Y0 .. Wave_Y1, Wave_X0 .. Wave_X1) of Float;
   type Field_Access is access Field;
   Crest : constant Field_Access := new Field;   --  сумма волн со знаком
   Power : constant Field_Access := new Field;   --  сумма модулей
   Green : constant Field_Access := new Field;   --  доля акцентных ударов

   type Profile is array
     (0 .. Natural (Wave_Speed * Wave_Life / Profile_Step) + 2) of Float;

   --  Длина волны на экране, пикселей: от 72 у нижней ноты до 23 у верхней.
   function Wavelength (P : Pitch) return Float is
     (72.0 * (Frequency (Pitch'First) / Frequency (P)) ** 0.455);

   procedure Draw_Waves (Position : Float; Pins : Pin_Array) is
      Prof : Profile;
   begin
      Crest.all := [others => [others => 0.0]];
      Power.all := [others => [others => 0.0]];
      Green.all := [others => [others => 0.0]];

      for P of Pins loop
         declare
            T : constant Float := Age (P.At_Degree, Position) * Seconds_Per_Step;
         begin
            if T < Wave_Life then
               declare
                  Lambda : constant Float   := Wavelength (P.Note);
                  Tau    : constant Float   := Decay (P.Note);
                  Front  : constant Float   := Wave_Speed * T;
                  SX     : constant Float   := Comb_X - 3.0;
                  SY     : constant Float   := Row_Y (P.Note) + 0.5;
                  Last   : constant Natural :=
                    Natural (Float'Floor (Front / Profile_Step));
                  Accent : constant Boolean :=
                    Is_Accent (Natural (P.At_Degree), P.Note);
                  R, Emitted, F, V, Phase : Float;
                  K : Natural;
               begin
                  --  Профиль волны вдоль радиуса: амплитуда язычка в момент,
                  --  когда эта часть волны его покинула.
                  for I in 0 .. Last loop
                     R       := Float (I) * Profile_Step;
                     Emitted := T - R / Wave_Speed;
                     --  Гребень — тонкая окружность: расстояние до ближайшего
                     --  гребня в пикселях даёт линию шириной в пиксель.
                     Phase := (Front - R) / Lambda;
                     Phase := (Phase - Float'Floor (Phase)) * Lambda;
                     Prof (I) := Clamp (Emitted / 0.06) * Exp (-Emitted / Tau)
                       / Sqrt (1.0 + R / 160.0)
                       * Clamp (1.2 - Float'Min (Phase, Lambda - Phase));
                  end loop;
                  Prof (Last + 1) := 0.0;

                  for Y in Integer'Max (Wave_Y0, Integer (Float'Floor (SY - Front)))
                        .. Integer'Min (Wave_Y1, Integer (Float'Ceiling (SY + Front)))
                  loop
                     for X in Wave_X0
                           .. Integer'Min (Wave_X1, Integer (Float'Ceiling (SX + Front)))
                     loop
                        R := Sqrt ((Float (X) + 0.5 - SX) ** 2
                                   + (Float (Y) + 0.5 - SY) ** 2);
                        if R < Front then
                           F := R / Profile_Step;
                           K := Natural (Float'Floor (F));
                           V := Prof (K) + (Prof (K + 1) - Prof (K)) * (F - Float (K));
                           Crest (Y, X) := Crest (Y, X) + V;
                           Power (Y, X) := Power (Y, X) + abs V;
                           if Accent then
                              Green (Y, X) := Green (Y, X) + abs V;
                           end if;
                        end if;
                     end loop;
                  end loop;
               end;
            end if;
         end;
      end loop;

      --  Гребни — светом, впадины — темнотой фона. Где волны встречаются,
      --  они складываются и гасят друг друга.
      for Y in Field'Range (1) loop
         for X in Field'Range (2) loop
            if Crest (Y, X) > 0.0 then
               Plot (X, Y,
                     Mix (Hair, Signal, Clamp (1.6 * Green (Y, X) / Power (Y, X))),
                     Wave_Gain * Float'Min (Crest (Y, X), 1.0)
                     * Clamp (Float (Y - Wave_Y0) / 70.0)
                     * Clamp (Float (Wave_Y1 - Y) / 12.0));
            end if;
         end loop;
      end loop;
   end Draw_Waves;

   --  Осциллограф: сорок миллисекунд звука, который сыграла бы гребёнка,
   --  с настоящими частотами язычков. Фазы плывут медленно, без мерцания.
   procedure Draw_Scope (Position : Float; Pins : Pin_Array) is
      Y_C    : constant Float := 797.0;
      Amp    : constant Float := 15.0;
      X0     : constant Float := Plate_X + 124.0;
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

      Ink := Mix (Iron, Chalk, Clamp (Sqrt (Energy)));
      Draw (Meta, Plate_X, Y_C + 5.0, "ЗВУК · 40 МС", Smoke, Tracking => 0.6);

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

   ------------------------------------------------------------------------
   --  Поле 03: гребёнка и валик

   procedure Draw_Roll (Position : Float; Pins : Pin_Array) is
      Base : constant Float := Float'Floor (Position);
      X    : Float;
   begin
      for P in Pitch loop
         H_Line (Comb_X, Roll_Right, Row_Y (P), Faint);
      end loop;
      for K in -1 .. 26 loop
         X := Comb_X + (Base + Float (K) + 0.5 - Position) * Step_W;
         if X > Comb_X and then X < Roll_Right then
            V_Line (X, Top, Bottom, Faint);
         end if;
      end loop;

      --  Начала фраз и подписи над валиком.
      for N in Index loop
         declare
            A    : constant Float := Ahead (Phrase_Of (N).Start, Position);
            Fade : Float;
         begin
            X := Comb_X + A * Step_W;
            if X > Comb_X - 80.0 and then X < Roll_Right + 80.0 then
               Fade := Clamp ((Roll_Right - 40.0 - X) / (3.0 * Step_W))
                 * Clamp ((X - Comb_X + 60.0) / 60.0);
               if X - Step_W / 2.0 > Comb_X then
                  V_Line (X - Step_W / 2.0, Top - 22.0, Bottom, Graphite, Fade);
               end if;
               Draw (Small, X - 8.0, Top - 12.0, Label (N),
                     (if Bernoulli.Is_Zero (N) then Iron else Smoke), Fade);
               if Natural (N) = 8 then
                  --  Число из «Примечания G» Лавлейс.
                  V_Line (X - 8.0, Top - 58.0, Top - 38.0, Gold, Fade);
                  Draw (Meta, X - 1.0, Top - 42.0, "ПРИМЕЧАНИЕ G, 1843", Smoke, Fade);
               end if;
            end if;
         end;
      end loop;

      --  Штифты: латунь числителя — точка, сталь знаменателя — кольцо.
      for P of Pins loop
         declare
            A : constant Float := Ahead (P.At_Degree, Position);
            E : constant Float := (if A <= 0.0 then Ring_Of (-A, 0.5) else 0.0);
            Alpha : Float;
            C     : Color;
         begin
            X := Comb_X + A * Step_W;
            if X > Comb_X - 12.0 and then X < Roll_Right + 20.0 then
               Alpha := Clamp ((Roll_Right - X) / (3.5 * Step_W))
                 * Clamp ((X - Comb_X + 12.0) / 12.0);
               C := Mix (Chalk, White, E);
               if P.Kind = Numerator then
                  Disc (X, Row_Y (P.Note), 6.5, C, Alpha);
               else
                  Ring (X, Row_Y (P.Note), 5.8, 1.6, C, Alpha);
               end if;
            end if;
         end;
      end loop;
   end Draw_Roll;

   procedure Draw_Comb (Position : Float; Pins : Pin_Array) is
      Last_Age : array (Pitch) of Float := [others => Float'Last];
      A        : Float;
   begin
      for P of Pins loop
         A := Age (P.At_Degree, Position);
         if A < Last_Age (P.Note) then
            Last_Age (P.Note) := A;
         end if;
      end loop;

      --  Основание гребёнки — ступенчатая пластина.
      for P in Pitch loop
         Rect (Plate_X, Row_Y (P) - Row_H / 2.0,
               Comb_X - 6.0 - Tooth_Length (P) + 1.0, Row_Y (P) + Row_H / 2.0,
               Carbon);
      end loop;
      Rect (Plate_X, Row_Y (Low_Register'Last) - Row_H / 2.0 - Gap,
            Comb_X - 6.0 - Tooth_Length (High_Register'First) + 1.0,
            Row_Y (Low_Register'Last) - Row_H / 2.0, Carbon);

      for P in Pitch loop
         declare
            Len  : constant Float := Tooth_Length (P);
            X0   : constant Float := Comb_X - 6.0 - Len;
            X1   : constant Float := Comb_X - 6.0;
            Y    : constant Float := Row_Y (P);
            T    : constant Float := Last_Age (P) * Seconds_Per_Step;
            E    : constant Float := Ring_Of (Last_Age (P), Decay (P));
            Amp  : constant Float := 5.0 * E * Sin (Two_Pi * Wobble (P) * T);
            Note_Step : constant Natural := Natural (Float'Floor (Wrap (Position - Float'Min (Last_Age (P), Float (Degrees))))) mod Degrees;
            Ink : constant Color :=
              (if Is_Accent (Note_Step, P) then Signal else Chalk);
            Edge : constant Color := Mix (Quiet, Ink, E);
            XA, U, DY, XB : Float;
         begin
            Draw (Meta, Plate_X + 14.0, Y + 5.0,
                  Image (Natural (P) mod 10), Mix (Iron, Chalk, E));

            --  Язычок — контур из света; при ударе заливается и дрожит.
            XA := X0;
            while XA < X1 loop
               XB := Float'Min (XA + 2.0, X1);
               U  := (XA + 1.0 - X0) / Len;
               DY := Amp * U * U;
               Rect (XA, Y - Tooth_Half + DY, XB, Y + Tooth_Half + DY, Ink, 0.85 * E);
               Rect (XA, Y - Tooth_Half + DY, XB, Y - Tooth_Half + 1.0 + DY, Edge);
               Rect (XA, Y + Tooth_Half - 1.0 + DY, XB, Y + Tooth_Half + DY, Edge);
               XA := XB;
            end loop;
            V_Line (X0, Y - Tooth_Half, Y + Tooth_Half, Edge);
            V_Line (X1 - 1.0, Y - Tooth_Half + Amp, Y + Tooth_Half + Amp, Edge);
         end;
      end loop;

      --  Линия касания — единственная золотая черта валика.
      V_Line (Comb_X - 3.0, Top - 22.0, Bottom + 8.0, Gold);
   end Draw_Comb;

   procedure Draw_Mechanism (Position : Float) is
      Pins : constant Pin_Array := Score.Pins;
   begin
      Draw (Meta, Plate_X, 112.0, "03 — ГРЕБЁНКА И ВАЛИК", Smoke, Tracking => 0.6);

      --  Легенда.
      declare
         X : Float := Right_X - Type_Faces.Width (Meta, "ЗНАМЕНАТЕЛЬ — АККОРД", 0.6);
      begin
         Draw (Meta, X, 112.0, "ЗНАМЕНАТЕЛЬ — АККОРД", Smoke, Tracking => 0.6);
         Ring (X - 14.0, 107.0, 5.0, 1.4, Chalk);
         X := X - 40.0 - Type_Faces.Width (Meta, "ЧИСЛИТЕЛЬ — МЕЛОДИЯ", 0.6);
         Draw (Meta, X, 112.0, "ЧИСЛИТЕЛЬ — МЕЛОДИЯ", Smoke, Tracking => 0.6);
         Disc (X - 14.0, 107.0, 5.5, Chalk);
      end;

      Draw_Waves (Position, Pins);
      Draw_Roll (Position, Pins);

      --  Валик уходит в темноту справа.
      for I in 0 .. 29 loop
         Rect (Roll_Right - Float (I + 1) * 4.0, Top - 60.0,
               Roll_Right - Float (I) * 4.0, Bottom + 2.0,
               Obsidian, (1.0 - Float (I) / 30.0) ** 1.5);
      end loop;
      Rect (Roll_Right, Top - 60.0, Float (Canvas.Width), Bottom + 2.0, Obsidian);

      Draw_Comb (Position, Pins);
      Draw_Scope (Position, Pins);

      --  Модули построения: один шаг валика и одна строка гребёнки.
      Hatch (Comb_X, Top - 40.0, Comb_X + Step_W, Top - 32.0, Hair, 0.7);
      Draw (Meta, Comb_X + Step_W + 8.0, Top - 31.0, "1× = 0,5 С", Smoke,
            Tracking => 0.6);
      Hatch (712.0, Row_Y (Pitch'Last) - Row_H / 2.0,
             724.0, Row_Y (Pitch'Last) + Row_H / 2.0, Hair, 0.7);
      Draw (Meta, 709.0, Top - 8.0, "1×", Smoke);
   end Draw_Mechanism;

   ------------------------------------------------------------------------
   --  Поле 01: полёт, который задаёт размер

   function Map_X (I : Natural) return Float is (Flight.Steps (I).Map_X);
   function Map_Y (I : Natural) return Float is (Flight.Steps (I).Map_Y);

   --  Прямоугольник построений поля 01: линии не заходят на текст.
   Map_Clip_X0 : constant Float := 472.0;
   Map_Clip_Y0 : constant Float := Bar_Y + 1.0;
   Map_Clip_X1 : constant Float := Column_X;
   Map_Clip_Y1 : constant Float := 322.0;

   --  Состояние полёта на шаге Step: участок, размер, доля, высота, курс.
   procedure Draw_Flight_State (Step : Natural; Alpha : Float) is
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
      HX   : constant Float  := Map_X (Step);
      HY   : constant Float  := Map_Y (Step);
      Rad  : constant Float  := Float (S.Track) * Ada.Numerics.Pi / 180.0;
      DX   : constant Float  := Sin (Rad);
      DY   : constant Float  := -Cos (Rad);
   begin
      Draw (Title, Margin, 163.0, Label, Chalk, Alpha);
      Draw (Title, Margin, 213.0, Image (S.Meter) & "/4" & Grouping, Chalk, Alpha);
      for I in 1 .. S.Meter loop
         Disc (Margin + 8.0 + Float (I - 1) * 34.0, 246.0,
               (if I = S.Beat then 8.0 else 4.0),
               (if I = S.Beat then Signal else Smoke), Alpha);
      end loop;

      --  Высота и транспортир путевого угла: сектор от севера по часовой.
      Draw (Small, Margin, 296.0, Feet, Chalk, Alpha);
      Sector (PX, PY, 14.0, 0.0, Float (S.Track), Iron, 0.8 * Alpha);
      Circle (PX, PY, 14.0, Hair, 0.7 * Alpha);
      V_Line (PX, PY - 20.0, PY, Hair, 0.7 * Alpha);
      Line (PX, PY, PX + 20.0 * DX, PY + 20.0 * DY, Hair, 0.9 * Alpha);
      Draw (Small, PX + 26.0, 296.0, Image (S.Track) & "°", Chalk, Alpha);
      Draw (Meta, PX + 32.0 + Type_Faces.Width (Small, Image (S.Track) & "°"),
            294.0, "ПУТЕВОЙ УГОЛ", Smoke, Alpha, Tracking => 0.6);

      --  Построение через самолёт: крест и линия курса во весь лист.
      H_Line (Map_Clip_X0, Map_Clip_X1, Float'Floor (HY), Hair, 0.22 * Alpha);
      V_Line (Float'Floor (HX), Map_Clip_Y0, Map_Clip_Y1, Hair, 0.22 * Alpha);
      Line (HX - 600.0 * DX, HY - 600.0 * DY, HX + 600.0 * DX, HY + 600.0 * DY,
            Hair, 0.55 * Alpha,
            Map_Clip_X0, Map_Clip_Y0, Map_Clip_X1, Map_Clip_Y1);
      Circle (HX, HY, 13.0, Signal, Alpha);
      Disc (HX, HY, 5.5, Signal, Alpha);
   end Draw_Flight_State;

   --  В последние две секунды оборота пройденный путь гаснет, и поле
   --  возвращается к началу разбега: стык цикла не виден.
   procedure Draw_Flight (Position : Float; Step : Natural) is
      Leave  : constant Float := Clamp ((358.0 - Position) / 2.0);
      Return_To_Start : constant Float := Clamp ((Position - 358.0) / 2.0);
      L, N   : Float;
   begin
      Draw (Meta, Margin, 112.0, "01 — " & Flight.Callsign & "   " & Flight.Route,
            Smoke, Tracking => 0.6);
      Draw (Meta, Margin, 340.0, Flight.Date & "   ·   " & Flight.Source,
            Smoke, Tracking => 0.6);
      Draw (Small, Margin, 372.0, "Числа Бернулли задают ноты, полёт — размер.", Smoke);

      --  Концентрические круги построения от точки начала разбега.
      for K in 1 .. 4 loop
         Circle (Map_X (0), Map_Y (0), 52.0 * Float (K), Hair, 0.16,
                 Map_Clip_X0, Map_Clip_Y0, Map_Clip_X1, Map_Clip_Y1);
      end loop;

      --  Весь путь — пунктир; пройденный — сплошная коралловая линия.
      for I in Flight.Steps'Range loop
         Disc (Map_X (I), Map_Y (I), 1.3, Quiet);
      end loop;
      for I in 1 .. Step loop
         L := Sqrt ((Map_X (I) - Map_X (I - 1)) ** 2 + (Map_Y (I) - Map_Y (I - 1)) ** 2);
         N := Float'Max (1.0, Float'Ceiling (L));
         for J in 0 .. Natural (N) - 1 loop
            Disc (Map_X (I - 1) + (Map_X (I) - Map_X (I - 1)) * Float (J) / N,
                  Map_Y (I - 1) + (Map_Y (I) - Map_Y (I - 1)) * Float (J) / N,
                  1.7, Signal, Leave);
         end loop;
      end loop;
      if Leave > 0.0 then
         Draw_Flight_State (Step, Leave);
      end if;
      if Return_To_Start > 0.0 then
         Draw_Flight_State (0, Return_To_Start);
      end if;
   end Draw_Flight;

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

   procedure Draw (Angle : Degree; Fraction : Float) is
      Position : constant Float   := Float (Angle) + Fraction;
      Step     : constant Natural := Natural (Angle);
      Now  : constant Moment  := Moment_At (Step);
   begin
      Clear (Obsidian);

      --  Каркас: линия и есть вёрстка.
      H_Line (0.0, Float (Canvas.Width), Bar_Y, Graphite);
      H_Line (0.0, Float (Canvas.Width), Band_Y, Graphite);
      V_Line (Column_X, Bar_Y, Band_Y, Graphite);
      H_Line (0.0, Column_X, Split_Y, Graphite);

      Draw_Flight (Position, Step);
      Draw_Program (Now, Step);
      Draw_Mechanism (Position);
      Draw_Top (Step);
      Draw_Now (Now, Position);
   end Draw;

end Box;
