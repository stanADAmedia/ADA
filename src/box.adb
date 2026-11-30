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

   ------------------------------------------------------------------------
   --  Звук, которого нет. Нота звучит там, где штифт задел крыло, и оттуда
   --  по воздуху расходятся круги; самолёт летит дальше, круги остаются.
   --  Низкие ноты — редкие широкие круги, высокие — частые и короткие.

   Wave_Speed   : constant := 200.0;   --  пикселей в секунду
   Wave_Life    : constant := 4.5;     --  секунд
   Wave_Gain    : constant := 0.40;
   Profile_Step : constant := 0.25;    --  пикселя

   Wave_X0 : constant Integer := Integer (Stage_X0);
   Wave_X1 : constant Integer := Integer (Stage_X1) - 1;
   Wave_Y0 : constant Integer := Integer (Stage_Y0);
   Wave_Y1 : constant Integer := Integer (Stage_Y1) - 1;

   type Field is array (Wave_Y0 .. Wave_Y1, Wave_X0 .. Wave_X1) of Float;
   type Field_Access is access Field;
   Crest : constant Field_Access := new Field;   --  сумма гребней
   Coral : constant Field_Access := new Field;   --  доля акцентных ударов

   type Profile is array
     (0 .. Natural (Wave_Speed * Wave_Life / Profile_Step) + 2) of Float;

   type Source is record
      X, Y, Front : Float;
      Accent      : Boolean;
      Prof        : Profile;
   end record;
   type Source_Array is array (1 .. 48) of Source;
   type Source_Access is access Source_Array;
   Sources : constant Source_Access := new Source_Array;
   Active  : Natural := 0;

   --  Длина волны на экране, пикселей: от 72 у нижней ноты до 23 у верхней.
   function Wavelength (P : Pitch) return Float is
     (72.0 * (Frequency (Pitch'First) / Frequency (P)) ** 0.455);

   --  Сложить волны всех источников в полосе строк Y_From .. Y_To.
   procedure Accumulate (Y_From, Y_To : Integer) is
      R, F, V : Float;
      K       : Natural;
   begin
      for I in 1 .. Active loop
         declare
            S : Source renames Sources (I);
         begin
            for Y in Integer'Max (Y_From, Integer (Float'Floor (S.Y - S.Front)))
                  .. Integer'Min (Y_To, Integer (Float'Ceiling (S.Y + S.Front)))
            loop
               for X in Integer'Max (Wave_X0, Integer (Float'Floor (S.X - S.Front)))
                     .. Integer'Min (Wave_X1, Integer (Float'Ceiling (S.X + S.Front)))
               loop
                  R := Sqrt ((Float (X) + 0.5 - S.X) ** 2 + (Float (Y) + 0.5 - S.Y) ** 2);
                  if R < S.Front then
                     F := R / Profile_Step;
                     K := Natural (Float'Floor (F));
                     V := S.Prof (K) + (S.Prof (K + 1) - S.Prof (K)) * (F - Float (K));
                     if V > 0.0 then
                        Crest (Y, X) := Crest (Y, X) + V;
                        if S.Accent then
                           Coral (Y, X) := Coral (Y, X) + V;
                        end if;
                     end if;
                  end if;
               end loop;
            end loop;
         end;
      end loop;
   end Accumulate;

   procedure Draw_Waves (Position, Fade : Float; Pins : Pin_Array) is
      Bands : constant := 4;
      Rows  : constant Integer := (Wave_Y1 - Wave_Y0 + Bands) / Bands;
   begin
      Crest.all := [others => [others => 0.0]];
      Coral.all := [others => [others => 0.0]];
      Active := 0;

      for P of Pins loop
         declare
            T : constant Float := (Position - Float (P.At_Degree)) * Seconds_Per_Step;
         begin
            if T >= 0.0 and then T < Wave_Life and then Active < Sources'Last then
               Active := Active + 1;
               declare
                  S      : Source renames Sources (Active);
                  Step   : constant Natural := Natural (P.At_Degree);
                  Lambda : constant Float   := Wavelength (P.Note);
                  Tau    : constant Float   := Decay (P.Note);
                  Last   : Natural;
                  R, Emitted, Phase : Float;
               begin
                  S.X      := Ribbon_X (Step, Offset (P.Note));
                  S.Y      := Ribbon_Y (Step, Offset (P.Note));
                  S.Front  := Wave_Speed * T;
                  S.Accent := Is_Accent (Step, P.Note);
                  Last     := Natural (Float'Floor (S.Front / Profile_Step));
                  --  Профиль вдоль радиуса: амплитуда язычка в момент, когда
                  --  эта часть волны его покинула; гребень — линия в пиксель.
                  for I in 0 .. Last loop
                     R       := Float (I) * Profile_Step;
                     Emitted := T - R / Wave_Speed;
                     Phase   := (S.Front - R) / Lambda;
                     Phase   := (Phase - Float'Floor (Phase)) * Lambda;
                     S.Prof (I) := Fade * Clamp (Emitted / 0.06) * Exp (-Emitted / Tau)
                       / Sqrt (1.0 + R / 160.0)
                       * Clamp (1.2 - Float'Min (Phase, Lambda - Phase));
                  end loop;
                  S.Prof (Last + 1) := 0.0;
               end;
            end if;
         end;
      end loop;

      --  Четыре полосы кадра считаются параллельно.
      declare
         task type Worker (Band : Natural);
         task body Worker is
            From : constant Integer := Wave_Y0 + Band * Rows;
         begin
            Accumulate (From, Integer'Min (Wave_Y1, From + Rows - 1));
         end Worker;
         W0 : Worker (0);
         W1 : Worker (1);
         W2 : Worker (2);
         W3 : Worker (3);
      begin
         null;
      end;

      for Y in Field'Range (1) loop
         for X in Field'Range (2) loop
            if Crest (Y, X) > 0.0 then
               Plot (X, Y, Mix (Hair, Signal, Clamp (1.6 * Coral (Y, X) / Crest (Y, X))),
                     Wave_Gain * Float'Min (Crest (Y, X), 1.0));
            end if;
         end loop;
      end loop;
   end Draw_Waves;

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

   --  Толстая линия из дисков: корпус самолёта, пройденный путь.
   procedure Stroke (X0, Y0, X1, Y1, R : Float; C : Color; Alpha : Float) is
      L : constant Float := Sqrt ((X1 - X0) ** 2 + (Y1 - Y0) ** 2);
      N : constant Natural := Natural (Float'Max (1.0, Float'Ceiling (L)));
   begin
      for J in 0 .. N loop
         Disc (X0 + (X1 - X0) * Float (J) / Float (N),
               Y0 + (Y1 - Y0) * Float (J) / Float (N), R, C, Alpha);
      end loop;
   end Stroke;

   --  Лента-партитура вдоль трека: края, ось регистров, тактовые черты
   --  по сильным долям полёта, штифты и подписи чисел.
   procedure Draw_Ribbon (Position, Leave : Float; Pins : Pin_Array) is
      Played_Upto : constant Float := Position;
      A, E, Rad, O : Float;
      C            : Color;
   begin
      for S in 0 .. Degrees - 2 loop
         for Side in 0 .. 1 loop
            O := (if Side = 0 then -Half_W else Half_W);
            Line (Ribbon_X (S, O), Ribbon_Y (S, O), Ribbon_X (S + 1, O),
                  Ribbon_Y (S + 1, O), Hair, 0.45);
         end loop;
         if Float (S + 1) <= Played_Upto then
            Stroke (CX (S), CY (S), CX (S + 1), CY (S + 1), 1.1, Signal, Leave);
         else
            Line (CX (S), CY (S), CX (S + 1), CY (S + 1), Hair, 0.18);
         end if;
         if Flight.Steps (S).Beat = 1 then
            Line (Ribbon_X (S, -Half_W), Ribbon_Y (S, -Half_W),
                  Ribbon_X (S, Half_W), Ribbon_Y (S, Half_W), Hair, 0.3);
         end if;
      end loop;

      for P of Pins loop
         declare
            S : constant Natural := Natural (P.At_Degree);
            X : constant Float   := Ribbon_X (S, Offset (P.Note));
            Y : constant Float   := Ribbon_Y (S, Offset (P.Note));
         begin
            A := Position - Float (S);
            if A >= 0.0 then
               E := Ring_Of (A, 0.6);
               C := Mix (Mix (Chalk, Iron, Leave), Signal, Clamp (E * 1.4));
            else
               E := 0.0;
               C := Chalk;
            end if;
            Rad := 2.1 + 2.6 * E;
            if P.Kind = Numerator then
               Disc (X, Y, Rad, C);
            else
               Ring (X, Y, Rad + 0.3, 1.0, C);
            end if;
         end;
      end loop;

      --  Подпись числа, которое звучит сейчас, у начала его фразы.
      declare
         Now : constant Moment := Moment_At (Natural (Float'Floor (Position)) mod Degrees);
         S   : constant Natural := Now.Start;
         O   : constant Float := -(Half_W + 18.0);
         Fade : constant Float := Leave * Clamp ((Position - Float (S)) / 0.35);
      begin
         if Now.Kind not in Coda | Silence and then Fade > 0.0 then
            Line (Ribbon_X (S, -Half_W), Ribbon_Y (S, -Half_W),
                  Ribbon_X (S, O + 6.0), Ribbon_Y (S, O + 6.0), Hair, 0.6 * Fade);
            Draw (Small, Ribbon_X (S, O) - 8.0, Ribbon_Y (S, O) + 7.0, Label (Now.N),
                  Chalk, Fade);
            if Natural (Now.N) = 8 then
               Draw (Meta, Ribbon_X (S, O) - 8.0, Ribbon_Y (S, O) + 26.0,
                     "ПРИМЕЧАНИЕ G, 1843", Smoke, Fade, Tracking => 0.6);
            end if;
         end if;
      end;
   end Draw_Ribbon;

   --  Самолёт. Крыло лежит поперёк ленты и служит гребёнкой: двадцать
   --  язычков, каждый вспыхивает и дрожит, когда его задевает штифт.
   procedure Draw_Plane (Position, Alpha : Float; Pins : Pin_Array) is
      X, Y, DX, DY : Float;
      NX, NY       : Float;
      Last_Age : array (Pitch) of Float := [others => Float'Last];
      A, E, T, Amp, O : Float;
      Span : constant Float := Half_W + 8.0;
   begin
      if Alpha <= 0.0 then
         return;
      end if;
      Locate (Position, X, Y, DX, DY);
      NX := DY;
      NY := -DX;

      for P of Pins loop
         A := Age (P.At_Degree, Position);
         if A < Last_Age (P.Note) then
            Last_Age (P.Note) := A;
         end if;
      end loop;

      --  Построение через самолёт: крест и линия курса во всю сцену.
      H_Line (Stage_X0, Stage_X1, Float'Floor (Y), Hair, 0.16 * Alpha);
      V_Line (Float'Floor (X), Stage_Y0, Stage_Y1, Hair, 0.16 * Alpha);
      Line (X - 2000.0 * DX, Y - 2000.0 * DY, X + 2000.0 * DX, Y + 2000.0 * DY,
            Hair, 0.4 * Alpha, Stage_X0, Stage_Y0, Stage_X1, Stage_Y1);
      Circle (X, Y, Span + 22.0, Signal, 0.55 * Alpha);

      --  Крыло-гребёнка.
      Stroke (X - NX * Span, Y - NY * Span, X + NX * Span, Y + NY * Span,
              1.0, Chalk, Alpha);
      for P in Pitch loop
         T   := Last_Age (P) * Seconds_Per_Step;
         E   := Ring_Of (Last_Age (P), Decay (P));
         Amp := 3.0 * E * Sin (Two_Pi * Wobble (P) * T);
         O   := Offset (P);
         Stroke (X + NX * O - DX * (4.0 + Amp), Y + NY * O - DY * (4.0 + Amp),
                 X + NX * O + DX * (4.0 - Amp), Y + NY * O + DY * (4.0 - Amp),
                 0.8 + 0.7 * E,
                 Mix (Quiet, (if Is_Accent (Natural (Float'Floor (Wrap
                        (Position - Float'Min (Last_Age (P), Float (Degrees)))))
                        mod Degrees, P) then Signal else Chalk), E),
                 Alpha);
      end loop;

      --  Корпус, нос и хвостовое оперение — коралл.
      Stroke (X - DX * 46.0, Y - DY * 46.0, X + DX * 44.0, Y + DY * 44.0, 3.6, Signal, Alpha);
      Disc (X + DX * 44.0, Y + DY * 44.0, 4.4, Signal, Alpha);
      Stroke (X - DX * 40.0 - NX * 20.0, Y - DY * 40.0 - NY * 20.0,
              X - DX * 40.0 + NX * 20.0, Y - DY * 40.0 + NY * 20.0, 2.4, Signal, Alpha);
      --  Стреловидные консоли поверх крыла-гребёнки.
      for Side in 0 .. 1 loop
         declare
            K : constant Float := (if Side = 0 then -1.0 else 1.0);
         begin
            Stroke (X + DX * 8.0, Y + DY * 8.0,
                    X + K * NX * (Span - 6.0) - DX * 14.0,
                    Y + K * NY * (Span - 6.0) - DY * 14.0, 2.0, Signal, Alpha);
         end;
      end loop;
   end Draw_Plane;

   --  Чистое окно вокруг самолёта: круги звука гаснут, силуэт читается.
   procedure Draw_Lens (Position, Alpha : Float) is
      X, Y, DX, DY : Float;
   begin
      if Alpha > 0.0 then
         Locate (Position, X, Y, DX, DY);
         for K in 0 .. 9 loop
            Disc (X, Y, Half_W + 46.0 - 3.0 * Float (K), Obsidian, 0.16 * Alpha);
         end loop;
      end if;
   end Draw_Lens;

   ------------------------------------------------------------------------
   --  Поле 01: полёт, который задаёт размер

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
      Line (PX, PY, PX + 20.0 * Sin (Float (S.Track), 360.0),
            PY - 20.0 * Cos (Float (S.Track), 360.0), Hair, 0.9 * Alpha);
      Draw (Small, PX + 26.0, 296.0, Image (S.Track) & "°", Chalk, Alpha);
      Draw (Meta, PX + 32.0 + Type_Faces.Width (Small, Image (S.Track) & "°"),
            294.0, "ПУТЕВОЙ УГОЛ", Smoke, Alpha, Tracking => 0.6);
   end Draw_Flight_State;

   --  Поле 01 и сцена. В последние две секунды оборота пройденный путь
   --  гаснет, самолёт возвращается к началу разбега: стык цикла не виден.
   procedure Draw_Flight (Position : Float; Step : Natural) is
      Leave  : constant Float := Clamp ((358.0 - Position) / 2.0);
      Return_To_Start : constant Float := Clamp ((Position - 358.0) / 2.0);
      Pins   : constant Pin_Array := Score.Pins;
   begin
      Draw (Meta, Margin, 112.0, "01 — " & Flight.Callsign & "   " & Flight.Route,
            Smoke, Tracking => 0.6);
      Draw (Meta, Margin, 340.0, Flight.Date & "   ·   " & Flight.Source,
            Smoke, Tracking => 0.6);
      Draw (Small, Margin, 372.0, "Числа Бернулли задают ноты, полёт — размер.", Smoke);
      if Leave > 0.0 then
         Draw_Flight_State (Step, Leave);
      end if;
      if Return_To_Start > 0.0 then
         Draw_Flight_State (0, Return_To_Start);
      end if;

      --  Сцена.
      Draw_Waves (Position, Leave, Pins);
      for K in 1 .. 5 loop
         Circle (CX (0), CY (0), 130.0 * Float (K), Hair, 0.12,
                 Stage_X0, Stage_Y0, Stage_X1, Stage_Y1);
      end loop;
      Draw (Meta, Column_X + 40.0, 112.0, "03 — ПОЛЁТ И ЕСТЬ ВАЛИК", Smoke,
            Tracking => 0.6);
      declare
         X : Float := Right_X - Type_Faces.Width (Meta, "ЗНАМЕНАТЕЛЬ — АККОРД", 0.6);
      begin
         Draw (Meta, X, 112.0, "ЗНАМЕНАТЕЛЬ — АККОРД", Smoke, Tracking => 0.6);
         Ring (X - 14.0, 107.0, 5.0, 1.4, Chalk);
         X := X - 40.0 - Type_Faces.Width (Meta, "ЧИСЛИТЕЛЬ — МЕЛОДИЯ", 0.6);
         Draw (Meta, X, 112.0, "ЧИСЛИТЕЛЬ — МЕЛОДИЯ", Smoke, Tracking => 0.6);
         Disc (X - 14.0, 107.0, 5.5, Chalk);
         X := X - 40.0 - Type_Faces.Width (Meta, "КРЫЛО — ГРЕБЁНКА", 0.6);
         Draw (Meta, X, 112.0, "КРЫЛО — ГРЕБЁНКА", Smoke, Tracking => 0.6);
         Rect (X - 22.0, 106.0, X - 6.0, 108.0, Chalk);
      end;
      Draw_Lens (Position, Leave);
      Draw_Lens (Position - Float (Degrees), Return_To_Start);
      Draw_Ribbon (Position, Leave, Pins);
      Draw_Plane (Position, Leave, Pins);
      Draw_Plane (Position - Float (Degrees), Return_To_Start, Pins);
      Draw_Scope (Position, Pins);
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
      Draw_Top (Step);
      Draw_Now (Now, Position);
   end Draw;

begin
   Build_Geometry;
end Box;
