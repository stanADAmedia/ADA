--  Станок Ады Лавлейс. «Аналитическая машина ткёт алгебраические узоры,
--  как жаккардовый станок ткёт цветы и листья» («Примечание A», 1843).
--
--  Каждый уток — шаг взлёта: ряд ткани поперёк трека. Рельеф под самолётом
--  вытканный переплетениями, по середине — партитура чисел Бернулли
--  коралловыми стежками. Перфокарта каждого утка — какие нити основы
--  подняты; цифра числа сдвигает переплетение.

package Loom is

   Opening_Frames : constant := 270;    --  9 секунд: слова Лавлейс
   Weaving_Frames : constant := 5400;   --  360 утков по полсекунды
   Finale_Frames  : constant := 390;    --  13 секунд: полотно целиком
   Total_Frames   : constant := Opening_Frames + Weaving_Frames + Finale_Frames;

   --  Ткань из данных; вызвать один раз после Map.Load.
   procedure Prepare (Elevation_Path : String);

   procedure Draw (Frame : Natural);

   --  Кадры для публикаций: без подписей-пояснений.
   --  Уток S, доля F; камера Zoom с центром (X, Y); Full — станок на весь экран.
   procedure Draw_Still (S : Natural; F, Zoom, X, Y : Float; Full : Boolean);
   procedure Draw_Finished_Cloth (Size : Float := 2.9);  --  готовое полотно, Size пикселей на нить
   procedure Draw_Cover;              --  обложка проекта

end Loom;
