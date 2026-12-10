# Render the actual cell placement in an OpenROAD database, without wires.
# Usage: PLACEMENT_ODB=path.odb PLACEMENT_PNG=path.png \
#   xvfb-run -a openroad -no_init -exit tools/visualization/render_placement.tcl
read_db $::env(PLACEMENT_ODB)

gui::show {
    gui::fit
    gui::set_display_controls "*" visible false
    gui::set_display_controls "Layers/*" visible true
    gui::set_display_controls "Instances/*" visible true
    gui::set_display_controls "Instances/Physical/Fill cell" visible false
    gui::set_display_controls "Shape Types/Routing/*" visible false
    gui::set_display_controls "Misc/Scale bar" visible true
    gui::set_display_controls "Misc/Detailed view" visible true
    set height [[[ord::get_db_block] getBBox] getDY]
    set resolution [expr {[ord::dbu_to_microns $height] / 1000.0}]
    save_image -resolution $resolution $::env(PLACEMENT_PNG)
} false
