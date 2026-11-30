--  Топографический лист под полётом: горизонтали, берега Темзы и доков,
--  взлётная полоса. Данные — assets/map.bin (tools/import_map.py),
--  в координатах сцены; рисует их Ада.

package Map is

   type Kind is (Contour, Index_Contour, Water_Edge, Runway);

   procedure Load (Path : String);

   Count : Natural := 0;   --  число ломаных

   function Kind_Of (L : Positive) return Kind;
   function Points (L : Positive) return Positive;
   function X (L : Positive; I : Positive) return Float;
   function Y (L : Positive; I : Positive) return Float;

   --  Рамка ломаной, чтобы не рисовать то, что вне кадра.
   procedure Bounds (L : Positive; X0, Y0, X1, Y1 : out Float);

   --  Вода в точке листа, 0.0 .. 1.0 (билинейно).
   function Water (WX, WY : Float) return Float;

end Map;
