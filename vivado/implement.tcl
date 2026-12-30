# Run from any directory: vivado -mode batch -source vivado/implement.tcl -tclargs <part>
# Out-of-context core implementation, not a board or Ethernet MAC design.
set root [file normalize [file join [file dirname [info script]] ..]]
set part [expr {$argc >= 1 ? [lindex $argv 0] : "xc7k325tffg900-2"}]
set out [file join $root build vivado]
file mkdir $out

read_verilog -sv [file join $root rtl itch_pkg.sv]
read_verilog -sv [file join $root rtl market_data_parser.sv]
read_xdc [file join $root vivado parser.xdc]
synth_design -top market_data_parser -part $part -mode out_of_context
report_utilization -file [file join $out utilization_synth.rpt]
write_checkpoint -force [file join $out synth.dcp]

opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force [file join $out routed.dcp]
report_utilization -file [file join $out utilization_routed.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file [file join $out timing_summary.rpt]
report_timing -delay_type max -max_paths 20 -file [file join $out setup_paths.rpt]
report_timing -delay_type min -max_paths 20 -file [file join $out hold_paths.rpt]
report_route_status -file [file join $out route_status.rpt]

set setup_path [get_timing_paths -delay_type max -max_paths 1]
set hold_path [get_timing_paths -delay_type min -max_paths 1]
if {[llength $setup_path] == 0 || [llength $hold_path] == 0} {
  error "No constrained setup/hold paths. Do not claim timing closure."
}
set wns [get_property SLACK [lindex $setup_path 0]]
set whs [get_property SLACK [lindex $hold_path 0]]
set f [open [file join $out timing_result.txt] w]
puts $f "part=$part"
puts $f "period_ns=4.000"
puts $f "setup_wns_ns=$wns"
puts $f "hold_whs_ns=$whs"
puts $f "context=out-of-context; assumed I/O delays, not board timing"
if {$wns < 0.0 || $whs < 0.0} {
  puts $f "timing=FAIL"
  close $f
  error "250 MHz target not met. Inspect timing reports."
}
puts $f "timing=PASS"
close $f
puts "250 MHz OOC timing checks passed; inspect timing_summary.rpt and check_timing before claiming closure."
