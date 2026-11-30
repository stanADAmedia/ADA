with Ada.Numerics.Elementary_Functions;

package body Waves is

   use Ada.Numerics.Elementary_Functions;

   Steps_Per_Second : constant := 120;          --  четыре подшага на кадр
   Dt     : constant Float := 1.0 / Float (Steps_Per_Second);

   C2     : constant Float := (Speed * Dt) ** 2;
   Gamma  : constant Float := 1.1;              --  затухание, 1/с
   Warmup : constant Float := 8.0;              --  секунд
   Two_Pi : constant Float := 2.0 * Ada.Numerics.Pi;

   type Grid is array (0 .. Height - 1, 0 .. Width - 1) of Float;
   type Grid_Access is access Grid;
   type Flags is array (0 .. Height - 1, 0 .. Width - 1) of Boolean;
   type Flags_Access is access Flags;

   Buffers : constant array (0 .. 2) of Grid_Access := [new Grid, new Grid, new Grid];
   Damp    : constant Grid_Access  := new Grid;    --  γ·Dt/2 в клетке
   Solid   : constant Flags_Access := new Flags'(others => (others => False));
   Prev, Cur, Next : Natural := 0;

   type Strike is record
      X, Y, Time, Freq, Tau : Float;
   end record;
   Strikes : array (1 .. 1024) of Strike;
   Count   : Natural := 0;

   Now : Integer := -1;     --  текущий подшаг; −1 — поле не задано

   procedure Add_Strike (X, Y, Time, Freq, Tau : Float) is
   begin
      Count := Count + 1;
      Strikes (Count) := (X - Float (Origin_X), Y - Float (Origin_Y), Time, Freq, Tau);
   end Add_Strike;

   procedure Block (X0, Y0, X1, Y1 : Float) is
   begin
      for J in Integer'Max (0, Integer (Float'Floor (Y0)) - Origin_Y)
            .. Integer'Min (Height - 1, Integer (Float'Ceiling (Y1)) - Origin_Y) loop
         for I in Integer'Max (0, Integer (Float'Floor (X0)) - Origin_X)
               .. Integer'Min (Width - 1, Integer (Float'Ceiling (X1)) - Origin_X) loop
            Solid (J, I) := True;
         end loop;
      end loop;
   end Block;

   procedure Reset is
   begin
      for B of Buffers loop
         B.all := [others => [others => 0.0]];
      end loop;
      Prev := 0; Cur := 1; Next := 2;
   end Reset;

   --  Один подшаг: схема «чехарда» с затуханием, четыре полосы параллельно.
   procedure Step (Sub : Integer) is
      Up : constant Grid_Access := Buffers (Prev);
      U  : constant Grid_Access := Buffers (Cur);
      Un : constant Grid_Access := Buffers (Next);
      Rows : constant := (Height - 2 + 3) / 4;

      procedure Band (From, To : Integer) is
         A : Float;
      begin
         for J in From .. To loop
            for I in 1 .. Width - 2 loop
               if Solid (J, I) then
                  Un (J, I) := 0.0;
               else
                  A := Damp (J, I);
                  Un (J, I) :=
                    (2.0 * U (J, I) - (1.0 - A) * Up (J, I)
                     + C2 * (U (J, I + 1) + U (J, I - 1) + U (J + 1, I) + U (J - 1, I)
                             - 4.0 * U (J, I)))
                    / (1.0 + A);
               end if;
            end loop;
         end loop;
      end Band;

      T : constant Float := Float (Sub) * Dt;
   begin
      declare
         task type Worker (K : Natural);
         task body Worker is
            From : constant Integer := 1 + K * Rows;
         begin
            Band (From, Integer'Min (Height - 2, From + Rows - 1));
         end Worker;
         W0 : Worker (0);
         W1 : Worker (1);
         W2 : Worker (2);
         W3 : Worker (3);
      begin
         null;
      end;

      --  Источники: язычок дрожит с частотой ноты и затухает.
      for S of Strikes (1 .. Count) loop
         declare
            Age : constant Float := T - S.Time;
         begin
            if Age >= 0.0 and then Age < 5.0 * S.Tau then
               declare
                  V  : constant Float :=
                    Float'Min (1.0, Age / 0.06) * Exp (-Age / S.Tau)
                    * Sin (Two_Pi * S.Freq * Age) * 0.9;
                  IX : constant Integer := Integer (Float'Floor (S.X));
                  IY : constant Integer := Integer (Float'Floor (S.Y));
                  FX : constant Float := S.X - Float (IX);
                  FY : constant Float := S.Y - Float (IY);
               begin
                  if IX in 1 .. Width - 3 and then IY in 1 .. Height - 3 then
                     Un (IY, IX)         := Un (IY, IX) + V * (1.0 - FX) * (1.0 - FY);
                     Un (IY, IX + 1)     := Un (IY, IX + 1) + V * FX * (1.0 - FY);
                     Un (IY + 1, IX)     := Un (IY + 1, IX) + V * (1.0 - FX) * FY;
                     Un (IY + 1, IX + 1) := Un (IY + 1, IX + 1) + V * FX * FY;
                  end if;
               end;
            end if;
         end;
      end loop;

      Prev := Cur; Cur := Next; Next := 3 - Prev - Cur;
   end Step;

   procedure Advance (T : Float) is
      Target : constant Integer := Integer (Float'Rounding (T * Float (Steps_Per_Second)));
   begin
      if Now < 0 or else Target < Now or else Target > Now + 2 * Steps_Per_Second then
         Reset;
         Now := Integer'Max (0, Target - Integer (Warmup * Float (Steps_Per_Second)));
      end if;
      while Now < Target loop
         Now := Now + 1;
         Step (Now);
      end loop;
   end Advance;

   procedure Sample (WX, WY : Float; U, GX, GY : out Float) is
      F  : constant Grid_Access := Buffers (Cur);
      X  : constant Float := WX - Float (Origin_X);
      Y  : constant Float := WY - Float (Origin_Y);
      IX : constant Integer := Integer (Float'Floor (X));
      IY : constant Integer := Integer (Float'Floor (Y));
      FX, FY, U00, U10, U01, U11 : Float;
   begin
      if IX < 0 or else IY < 0 or else IX > Width - 2 or else IY > Height - 2 then
         U := 0.0; GX := 0.0; GY := 0.0;
         return;
      end if;
      FX := X - Float (IX);
      FY := Y - Float (IY);
      U00 := F (IY, IX);     U10 := F (IY, IX + 1);
      U01 := F (IY + 1, IX); U11 := F (IY + 1, IX + 1);
      U  := (U00 * (1.0 - FX) + U10 * FX) * (1.0 - FY) + (U01 * (1.0 - FX) + U11 * FX) * FY;
      GX := (U10 - U00) * (1.0 - FY) + (U11 - U01) * FY;
      GY := (U01 - U00) * (1.0 - FX) + (U11 - U10) * FX;
   end Sample;

begin
   --  Затухание: слабое везде и сильное у краёв сетки — волны уходят,
   --  а не отражаются от края листа.
   for J in 0 .. Height - 1 loop
      for I in 0 .. Width - 1 loop
         declare
            D : constant Float :=
              Float (Integer'Min (Integer'Min (I, Width - 1 - I),
                                  Integer'Min (J, Height - 1 - J)));
            Edge : constant Float := Float'Max (0.0, 1.0 - D / 60.0);
         begin
            Damp (J, I) := (Gamma + 40.0 * Edge * Edge) * Dt / 2.0;
         end;
      end loop;
   end loop;
end Waves;
