# Registered-interface core benchmark, not a physical board pinout.
# No external pin timing is claimed. All internal registers, including
# launch/capture registers, are clocked and must meet setup and hold.
create_clock -name parser_clk -period 4.000 [get_ports clk]
