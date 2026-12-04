// Conifers, logs and stumps close to the camera: needle tips break up into
// alpha-tested tufts. See tree_common.gdshaderinc for the vertex data layout.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;

#define NEEDLE_FRINGE
#include "res://shaders/world/tree_common.gdshaderinc"
