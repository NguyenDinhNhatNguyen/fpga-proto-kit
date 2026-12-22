# Vivado non-project build. Run through the Makefile, or:
#   vivado -mode batch -source flow/vivado/build.tcl -log $OUT_DIR/vivado.log -journal $OUT_DIR/vivado.jou
# Inputs (environment):
#   STEP      check | synth | impl | bit   (each step runs the ones before it if their checkpoint is missing)
#   OUT_DIR   run folder; reports use the names summary.py reads
#   PART TOP FL_TCL (from filelist.py tcl)  CONSTRS (space-separated .xdc)  GENERICS (NAME=VALUE ...)
#   EXTRA_DEFINES (NAME or NAME=VALUE ..., added to the filelist defines)
#   SYNTH_ARGS IMPL_DIRECTIVE  optional extra synth_design args / directive for place and route

proc env_or {name default} { if {[info exists ::env($name)] && $::env($name) ne ""} { return $::env($name) } ; return $default }
proc need {name} {
    set v [env_or $name ""]
    if {$v eq "" || $v eq "TBD"} { puts "ERROR: $name is not set"; exit 2 }
    return $v
}

set step   [env_or STEP bit]
set out    [need OUT_DIR]
set part   [need PART]
set top    [need TOP]
set fl_tcl [need FL_TCL]
set constrs  [env_or CONSTRS ""]
set generics [env_or GENERICS ""]
set synth_args [env_or SYNTH_ARGS ""]
set impl_dir   [env_or IMPL_DIRECTIVE Default]
file mkdir $out
source $fl_tcl
foreach d [env_or EXTRA_DEFINES ""] { lappend FL_DEFINES $d }

proc read_sources {} {
    foreach f $::FL_FILES {
        switch -- [string tolower [file extension $f]] {
            .sv   { read_verilog -sv $f }
            .v    { read_verilog $f }
            .svh  - .vh { }
            .vhd  - .vhdl { read_vhdl $f }
            .xci  { read_ip $f }
            .xdc  { read_xdc $f }
            default { puts "WARNING: skipped unknown file type $f" }
        }
    }
    foreach x $::constrs { read_xdc $x }
}

proc synth_opts {} {
    set o [list -top $::top -part $::part]
    if {[llength $::FL_INCDIRS]} { lappend o -include_dirs $::FL_INCDIRS }
    foreach d $::FL_DEFINES { lappend o -verilog_define $d }
    foreach g $::generics  { lappend o -generic $g }
    return [concat $o $::synth_args]
}

proc do_synth {} {
    read_sources
    if {[llength [get_ips -quiet]]} { synth_ip [get_ips] }
    synth_design {*}[synth_opts]
    write_checkpoint -force $::out/post_synth.dcp
    report_utilization -file $::out/util_synth.rpt
    report_timing_summary -max_paths 10 -file $::out/timing_synth.rpt
    check_timing -file $::out/check_timing.rpt
}

proc do_impl {} {
    if {![file exists $::out/post_synth.dcp]} { do_synth } else { open_checkpoint $::out/post_synth.dcp }
    opt_design
    place_design -directive $::impl_dir
    phys_opt_design
    route_design -directive $::impl_dir
    write_checkpoint -force $::out/post_route.dcp
    report_timing_summary -max_paths 20 -report_unconstrained -file $::out/timing_summary.rpt
    report_methodology -file $::out/methodology.rpt
    report_utilization -file $::out/util.rpt
    report_clock_utilization -file $::out/clock_util.rpt
    catch { report_cdc -file $::out/cdc.rpt }
}

switch -- $step {
    check {
        read_sources
        synth_design -rtl -name rtl_check {*}[synth_opts]
        puts "CHECK DONE: elaboration passed"
    }
    synth { do_synth }
    impl  { do_impl }
    bit   {
        if {![file exists $out/post_route.dcp]} { do_impl } else { open_checkpoint $out/post_route.dcp }
        write_bitstream -force $out/$top.bit
        catch { write_debug_probes -force $out/$top.ltx }
    }
    default { puts "ERROR: unknown STEP $step"; exit 2 }
}
