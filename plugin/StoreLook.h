// How the store's own menu has the game expose its picture: read from it with F7 at the Griffin counter. It measures the
// brightness only as far as a metre or two from the camera, so by the gun and not by the shop: that is why its guns look
// the same everywhere and the shop behind stays dark. Pushed over the shop's own values while our menu is up.
#pragma once
#include <cstdint>
namespace store {
struct Value { uint32_t name; float value; };
inline constexpr Value kLook[] = {
    {0x83889152, 0.0f},  // indirect_light_opt_reflection_ray_budget_alpha
    {0x0B6CAF8F, 0.0f},  // indirect_light_opt_reflection_ray_budget_water
    {0x24318FB2, 0.3f},  // indirect_light_opt_reflection_roughness_cutoff_int_max
    {0x7E7FE08E, 0.05f},  // indirect_light_opt_reflection_roughness_cutoff_alpha_int_min
    {0x629D1F79, 0.1f},  // indirect_light_opt_reflection_roughness_cutoff_alpha_int_max
    {0x3040BD3D, 2.0f},  // postfx_grad_top_dynamic_mult
    {0x0D16C647, 0.5f},  // postfx_grad_middle_dynamic_mult
    {0x063436CE, 2.0f},  // postfx_grad_bot_dynamic_mult
    {0x4981B5BB, 2.0f},  // postfx_grad_left_dynamic_mult
    {0xE94763CC, 0.5f},  // postfx_grad_center_dynamic_mult
    {0x3D8514CC, 2.0f},  // postfx_grad_right_dynamic_mult
    {0x011BFCA3, 0.0f},  // postfx_grad_dynamic_contrast_heuristic_enable
    {0xA98E21B0, 0.0f},  // postfx_grad_dynamic_contrast_heuristic_contrast_min
    {0xE7BE9540, 1.0f},  // postfx_grad_dynamic_contrast_heuristic_contrast_max
    {0x4CD18AE2, -1.0f},  // postfx_grad_dynamic_contrast_heuristic_remap_min
    {0xFCA14F0F, 1.0f},  // postfx_grad_dynamic_contrast_heuristic_remap_max
    {0x014489FC, 0.2f},  // postfx_grad_color_min
    {0x5DB6576B, 0.05f},  // postfx_grad_temporal_rate
    {0x347839CE, 1.0f},  // postfx_exposure_albedo_free_luminance_amount
    {0x7A7C4D09, -0.144673f},  // postfx_exposure_spot_meter_x
    {0x2D3EB28F, -0.15873f},  // postfx_exposure_spot_meter_y
    {0x75FAE3ED, 1.34921f},  // postfx_exposure_spot_meter_width
    {0xBBA70274, 0.833333f},  // postfx_exposure_spot_meter_height
    {0x360ED07A, 0.0f},  // postfx_exposure_spot_meter_portal_width_multiplier
    {0xA8E867EA, 0.2f},  // postfx_exposure_lowlights_percent
    {0x85A633D7, 0.15f},  // postfx_exposure_highlights_percent
    {0xDBFEE940, 0.0f},  // postfx_exposure_luminance_depth_weight_start_distance
    {0x851DB6C4, 1.0f},  // postfx_exposure_luminance_depth_weight_mid_distance
    {0xFE429DE5, 2.0f},  // postfx_exposure_luminance_depth_weight_end_distance
    {0x885ED245, 1.0f},  // postfx_exposure_luminance_depth_weight_min
    {0x7FF8C18D, 1.0f},  // postfx_exposure_luminance_depth_weight_mid
    {0x1DDA740A, 0.030867f},  // postfx_exposure_luminance_depth_weight_max
    {0xF4C97167, 0.18f},  // postfx_exposure_key_value
    {0x4BAA8E45, -32.0f},  // postfx_exposure_compensation_input_ev_min
    {0x22775737, 32.0f},  // postfx_exposure_compensation_input_ev_max
    {0x53FA45DC, 10.0f},  // postfx_exposure_compensation_ev_min
    {0x770894F4, -10.0f},  // postfx_exposure_compensation_ev_max
    {0x2590B973, 0.451f},  // postfx_exposure_compensation_curve_exp
    {0xEC496481, -14.0f},  // postfx_exposure_compensation_ev_cp0_x
    {0xBF7B0AE5, 2.0f},  // postfx_exposure_compensation_ev_cp0_y
    {0x27D4B88D, -0.725098f},  // postfx_exposure_compensation_ev_cp0_tan_in
    {0x5B896F21, -0.725098f},  // postfx_exposure_compensation_ev_cp0_tan_out
    {0xD598BD07, -11.3926f},  // postfx_exposure_compensation_ev_cp1_x
    {0xE63D5E50, 1.7686f},  // postfx_exposure_compensation_ev_cp1_y
    {0x36B887A4, -0.17749f},  // postfx_exposure_compensation_ev_cp1_tan_in
    {0x620E1E28, -0.17749f},  // postfx_exposure_compensation_ev_cp1_tan_out
    {0x9E0280A6, -11.972f},  // postfx_exposure_compensation_ev_cp2_x
    {0x1D917FD2, 2.18422f},  // postfx_exposure_compensation_ev_cp2_y
    {0x64F4D2FA, -0.0149994f},  // postfx_exposure_compensation_ev_cp2_tan_in
    {0x236C27E8, -0.0149994f},  // postfx_exposure_compensation_ev_cp2_tan_out
    {0x33599F41, -0.031459f},  // postfx_exposure_compensation_ev_cp3_x
    {0x5F5BF745, -2.36132f},  // postfx_exposure_compensation_ev_cp3_y
    {0x2F228670, 7.1759f},  // postfx_exposure_compensation_ev_cp4_x
    {0x0C3BC0A3, -5.10503f},  // postfx_exposure_compensation_ev_cp4_y
    {0xB3C9DAD4, 25.0179f},  // postfx_exposure_compensation_ev_cp5_x
    {0xC5747E29, -11.9477f},  // postfx_exposure_compensation_ev_cp5_y
    {0x3BEFBFC2, 32.0f},  // postfx_exposure_compensation_ev_cp6_x
    {0x27F597CE, -14.5795f},  // postfx_exposure_compensation_ev_cp6_y
    {0xE23A8279, 0.0f},  // postfx_exposure
    {0x34A0C760, 0.0f},  // postfx_exposure_tweak
    {0xEAEA376D, -12.9f},  // postfx_exposure_min
    {0x7987A432, 3.0f},  // postfx_exposure_max
    {0xB7748293, -32.0f},  // postfx_exposure_contrast_ev_min
    {0x1A7D882B, -31.0f},  // postfx_exposure_contrast_ev_max
    {0x1936BF0A, 1.0f},  // postfx_exposure_contrast_curve_exp
    {0x872590E7, 0.0f},  // postfx_exposure_contrast_comp_amount
    {0xA0FEC4BB, 0.0f},  // postfx_exposure_localized_start
    {0x5C2D2885, 1.0f},  // postfx_exposure_localized_end
    {0x93A1BB75, 0.1f},  // postfx_exposure_localized_max
    {0x46BF44A0, 0.0f},  // postfx_exposure_perpixel_start
    {0x8EC201AC, 1.0f},  // postfx_exposure_perpixel_end
    {0x1A575157, 0.2f},  // postfx_exposure_perpixel_max
    {0xB1E319D2, 0.95f},  // postfx_local_exposure_sh_contrast
    {0x19835960, 1.0f},  // postfx_local_exposure_hl_contrast
    {0x595FA22A, 1.0f},  // postfx_local_exposure_dt_contrast
    {0x9438948A, 0.6f},  // postfx_local_exposure_blur_lum_amount
    {0xCDFAB24D, 1.0f},  // postfx_histogram_contrast_stats_temporal_rate
    {0xAE98C911, 0.65f},  // postfx_exposure_adaption_step_mult
    {0xE9552AA4, 0.0f},  // postfx_exposure_blend_curve_weight
    {0x90DD4F29, 0.0f},  // postfx_exposure_perpixel_amount
    {0x03DA28D9, 6020.0f},  // postfx_white_balance_dst_color_temp
    {0x858545CF, 1.0f},  // postfx_white_balance_auto_color_temp_blend
    {0x5B11A222, 1.0f},  // postfx_white_balance_auto_color_tint_blend
    {0x72741185, 2500.0f},  // postfx_white_balance_auto_color_temp_min
    {0x38C4D63C, 130944.0f},  // postfx_white_balance_auto_color_temp_max
    {0xDEF8378D, 0.018f},  // postfx_white_balance_auto_mode_blend_bias
    {0x41A27814, 0.3f},  // postfx_white_balance_auto_mode_blend_scale
    {0x5742D42B, 0.6f},  // postfx_white_balance_auto_model_probe_illum_ratio
    {0xA5AE068E, -0.2f},  // postfx_white_balance_auto_mode_blend_tint_bias
    {0xCC0FCC6C, 0.3f},  // postfx_white_balance_auto_mode_blend_tint_scale
};
inline constexpr uint32_t kSpeed = 0xAE98C911;                // postfx_exposure_adaption_step_mult
inline constexpr float kFollow = 0.65f;
}  // namespace store
