open_project DigitalLogicAnalyzer.xpr
synth_design -top top
opt_design
place_design
route_design
report_timing_summary -file build/timing.rpt
report_utilization -file build/utilization.rpt
if {[get_property SLACK [get_timing_paths]] < 0} {error "Setup timing failed"}
write_bitstream -force build/analyzer.bit
