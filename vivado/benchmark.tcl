# Vivado 2022.2+ registered-interface core timing benchmark.
# Run: vivado -mode batch -source vivado/benchmark.tcl -tclargs xc7a100tcsg324-2
set root [file normalize [file join [file dirname [info script]] ..]]
set part [expr {$argc >= 1 ? [lindex $argv 0] : "xc7a100tcsg324-2"}]
set out [file join $root build vivado_benchmark]
file mkdir $out
read_verilog -sv [file join $root rtl itch_pkg.sv]
read_verilog -sv [file join $root rtl market_data_parser.sv]
read_verilog -sv [file join $root vivado parser_benchmark_top.sv]
read_xdc [file join $root vivado benchmark.xdc]
synth_design -top parser_benchmark_top -part $part -mode out_of_context
report_utilization -hierarchical -file [file join $out utilization_synth.rpt]
opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force [file join $out routed.dcp]
report_route_status -file [file join $out route_status.rpt]
report_utilization -hierarchical -file [file join $out utilization_routed.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file [file join $out timing_summary.rpt]

set regs [all_registers]
if {[llength $regs] == 0} { error "No registers recognized in timing design" }
report_timing -from $regs -to $regs -delay_type max -max_paths 20 -file [file join $out setup_paths.rpt]
report_timing -from $regs -to $regs -delay_type min -max_paths 20 -file [file join $out hold_paths.rpt]
set setup_path [get_timing_paths -from $regs -to $regs -delay_type max -max_paths 1]
set hold_path [get_timing_paths -from $regs -to $regs -delay_type min -max_paths 1]
if {[llength $setup_path] == 0 || [llength $hold_path] == 0} {
  error "No constrained register-to-register setup/hold paths"
}
set wns [get_property SLACK [lindex $setup_path 0]]
set whs [get_property SLACK [lindex $hold_path 0]]
set f [open [file join $out timing_result.txt] w]
puts $f "part=$part"
puts $f "period_ns=4.000"
puts $f "setup_wns_ns=$wns"
puts $f "hold_whs_ns=$whs"
puts $f "context=registered-interface out-of-context benchmark; all register-to-register paths, not external board I/O"
puts $f "benchmark_registers=[llength $regs]"
if {$wns < 0.0 || $whs < 0.0} {
  puts $f "timing=FAIL"
  close $f
  error "250 MHz registered-interface timing target not met. Inspect worst setup/hold paths."
}
puts $f "timing=PASS"
close $f
puts "250 MHz register-to-register timing checks passed. Inspect route status and timing summary before claiming closure."
