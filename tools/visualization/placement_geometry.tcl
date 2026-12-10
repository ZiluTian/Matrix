# Export die/core bounds and placed instance boxes from an OpenROAD database.
# Usage: PLACEMENT_ODB=path.odb PLACEMENT_TSV=path.tsv \
#   openroad -no_init -exit tools/visualization/placement_geometry.tcl
read_db $::env(PLACEMENT_ODB)
set block [ord::get_db_block]
set output [open $::env(PLACEMENT_TSV) w]

proc bounds {rect} {
    return [list [$rect xMin] [$rect yMin] [$rect xMax] [$rect yMax]]
}

puts $output "design\t[$block getName]"
puts $output "dbu\t[$block getDbUnitsPerMicron]"
puts $output [join [linsert [bounds [$block getDieArea]] 0 die] "\t"]
puts $output [join [linsert [bounds [$block getCoreArea]] 0 core] "\t"]
foreach instance [$block getInsts] {
    if {![$instance isPlaced]} {
        continue
    }
    set master [$instance getMaster]
    set record [list [$instance getName] [$master getName] [$master getType]]
    puts $output [join [concat $record [bounds [$instance getBBox]]] "\t"]
}
close $output
