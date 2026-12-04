// Distant conifers: same look as tree_near without alpha testing (keeps
// early depth rejection on phones). See tree_common.gdshaderinc.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;

#include "res://shaders/world/tree_common.gdshaderinc"
