# 250 MHz target, core-only. External delays are assumptions, not board measurements.
create_clock -name parser_clk -period 4.000 [get_ports clk]
set input_ports [get_ports -filter {DIRECTION == IN && NAME != clk}]
set output_ports [get_ports -filter {DIRECTION == OUT}]
set_input_delay -clock parser_clk -max 0.500 $input_ports
set_input_delay -clock parser_clk -min 0.000 $input_ports
set_output_delay -clock parser_clk -max 0.500 $output_ports
set_output_delay -clock parser_clk -min 0.000 $output_ports
