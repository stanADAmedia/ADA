--  Кадр 1920 × 1080 и несколько примитивов со сглаживанием.
--  Готовый кадр уходит в стандартный вывод как сырые байты RGB.

package Canvas is

   Width  : constant := 1920;
   Height : constant := 1080;

   type Color is record
      R, G, B : Float;
   end record;

   function Hex (Code : Natural) return Color is
     ((Float (Code / 16#10000#) / 255.0,
       Float (Code / 16#100# mod 16#100#) / 255.0,
       Float (Code mod 16#100#) / 255.0));

   function Mix (A, B : Color; T : Float) return Color;

   procedure Clear (C : Color);

   --  Камера: точка листа (Focus_X, Focus_Y) встаёт в центр кадра
   --  с увеличением Zoom. Действует на все примитивы и текст; Plot и Clear —
   --  всегда в пикселях кадра. По умолчанию — без увеличения.
   procedure Set_View (Zoom, Focus_X, Focus_Y : Float);
   procedure Reset_View;
   function View_Zoom return Float;
   function VX (X : Float) return Float;
   function VY (Y : Float) return Float;

   --  Смешать один пиксель с цветом C с непрозрачностью A.
   procedure Plot (X, Y : Integer; C : Color; A : Float);

   procedure Rect (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float := 1.0);
   procedure Disc (CX, CY, R : Float; C : Color; Alpha : Float := 1.0);
   procedure Ring (CX, CY, R, Thick : Float; C : Color; Alpha : Float := 1.0);

   --  Прямоугольник со скруглёнными углами: заливка или контур толщиной Thick.
   procedure Round_Box (X0, Y0, X1, Y1, Radius : Float; C : Color;
                        Thick : Float := 0.0; Alpha : Float := 1.0);

   --  Волосяные линии в 1 пиксель.
   procedure H_Line (X0, X1, Y : Float; C : Color; Alpha : Float := 1.0);
   procedure V_Line (X, Y0, Y1 : Float; C : Color; Alpha : Float := 1.0);

   --  Прямая со сглаживанием толщиной в пиксель, только внутри
   --  прямоугольника отсечения.
   procedure Line (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float := 1.0;
                   Clip_X0 : Float := 0.0; Clip_Y0 : Float := 0.0;
                   Clip_X1 : Float := Float (Width);
                   Clip_Y1 : Float := Float (Height));

   --  Окружность толщиной в пиксель, отсечённая прямоугольником.
   procedure Circle (CX, CY, R : Float; C : Color; Alpha : Float := 1.0;
                     Clip_X0 : Float := 0.0; Clip_Y0 : Float := 0.0;
                     Clip_X1 : Float := Float (Width);
                     Clip_Y1 : Float := Float (Height));

   --  Сектор круга по компасу: от севера по часовой стрелке, градусы.
   procedure Sector (CX, CY, R, From_Deg, To_Deg : Float; C : Color;
                     Alpha : Float := 1.0);

   --  Штриховка под 45° с контуром — модуль построения.
   procedure Hatch (X0, Y0, X1, Y1 : Float; C : Color; Alpha : Float := 1.0);

   --  Наплыв: запомнить кадр, нарисовать следующий и смешать их.
   procedure Save;
   procedure Blend_Saved (A : Float);   --  A = 0 — сохранённый кадр, 1 — новый

   procedure Emit;

end Canvas;
