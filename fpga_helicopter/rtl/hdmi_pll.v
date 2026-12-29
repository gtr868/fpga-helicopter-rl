// ============================================================================
// 模块名称: hdmi_pll
// 功能说明: Cyclone IV E altpll 封装
//           输入 50MHz -> 输出 c0 = 27.0 MHz (像素时钟), c1 = 135.0 MHz (5x 串行时钟)
//           50 * 27 / 50 = 27 MHz; 50 * 27 / 10 = 135 MHz
// ============================================================================
module hdmi_pll (
    input  wire areset,
    input  wire inclk0,
    output wire c0,      // 27 MHz
    output wire c1,      // 135 MHz
    output wire locked
);

    wire [4:0] sub_wire0;
    wire       sub_wire1;

    assign c0     = sub_wire0[0];
    assign c1     = sub_wire0[1];
    assign locked = sub_wire1;

    altpll #(
        .bandwidth_type          ("AUTO"),
        .clk0_divide_by          (50),
        .clk0_duty_cycle         (50),
        .clk0_multiply_by        (27),
        .clk0_phase_shift        ("0"),
        .clk1_divide_by          (10),
        .clk1_duty_cycle         (50),
        .clk1_multiply_by        (27),
        .clk1_phase_shift        ("0"),
        .compensate_clock        ("CLK0"),
        .inclk0_input_frequency  (20000), // 50 MHz = 20000 ps
        .intended_device_family  ("Cyclone IV E"),
        .lpm_hint                ("CBX_MODULE_PREFIX=hdmi_pll"),
        .lpm_type                ("altpll"),
        .operation_mode          ("NORMAL"),
        .pll_type                ("AUTO"),
        .port_areset             ("PORT_USED"),
        .port_inclk0             ("PORT_USED"),
        .port_locked             ("PORT_USED"),
        .port_clk0               ("PORT_USED"),
        .port_clk1               ("PORT_USED"),
        .width_clock             (5)
    ) altpll_component (
        .areset   (areset),
        .inclk    ({1'b0, inclk0}),
        .clk      (sub_wire0),
        .locked   (sub_wire1),
        .activeclock (),
        .clkbad   (),
        .clkena   ({6{1'b1}}),
        .clkloss  (),
        .clkswitch (1'b0),
        .configupdate (1'b0),
        .enable0  (),
        .enable1  (),
        .extclk   (),
        .extclkena ({4{1'b1}}),
        .fbin     (1'b1),
        .fbmimicbidir (),
        .fbout    (),
        .fref     (),
        .icdrclk  (),
        .pfdena   (1'b1),
        .phasecounterselect ({4{1'b1}}),
        .phasedone (),
        .phasestep (1'b1),
        .phaseupdown (1'b1),
        .pllena   (1'b1),
        .scanaclr (1'b0),
        .scanclk  (1'b0),
        .scanclkena (1'b1),
        .scandata (1'b0),
        .scandataout (),
        .scandone (),
        .scanread (1'b0),
        .scanwrite (1'b0),
        .sclkout0 (),
        .sclkout1 (),
        .vcooverrange (),
        .vcounderrange ()
    );

endmodule
