/**
 * src/lib/pattern-image-map.ts
 * Web ERP static pattern elevation image resolver & URL sanitizer.
 * Mirrors AluproImageRegistry.resolvePatternAsset() from toolkit_app/lib/data/alupro_image_registry.dart
 * and alupro_image_map.json['patterns'] so both newly synced v0.2.4+ projects and legacy pre-v0.2.4
 * projects resolve crisp architectural elevation diagrams from /assets/alupro/ & /assets/profiles/.
 */

const CUSTOM_PATTERN_OVERRIDES: Record<string, string> = {
  c2_nex_s2_card: "/assets/profiles/nex_pat_s2.png",
  c2_nex_s2_top_card: "/assets/profiles/nex_pat_s2_top.png",
  c2_nex_s3_card: "/assets/profiles/nex_pat_s3.png",
  c2_nex_s4_card: "/assets/profiles/nex_pat_s4.png",
  c2_nex_win1_card: "/assets/profiles/nex_pat_win1.png",
  c2_nex_win1_bot_card: "/assets/profiles/nex_pat_win1_bot.png",
  c2_nex_win1_top_card: "/assets/profiles/nex_pat_win1_top.png",
  c2_nex_win2_card: "/assets/profiles/nex_pat_win2.png",
  c2_nex_fix1_card: "/assets/profiles/nex_pat_fix1.png",
  c2_nex_fix2_card: "/assets/profiles/nex_pat_fix2.png",
  c2_nex_fix3_card: "/assets/profiles/nex_pat_fix3.png",
  c2_nex_fix4_card: "/assets/profiles/nex_pat_fix4.png",
  c2_alu_hang1_card: "/assets/profiles/alumet_pat_hang1.png",
  c2_alu_hang2_card: "/assets/profiles/alumet_pat_hang2.png",
  c1_mkt_s2_top: "/assets/profiles/mkt_pat_s2_top.png",
  c1_mkt_s2_bot: "/assets/profiles/mkt_pat_s2_bot.png",
  c1_mkt_1s1f_top: "/assets/profiles/mkt_pat_1s1f_top.png",
  c1_mkt_1s1f_bot: "/assets/profiles/mkt_pat_1s1f_bot.png",
  c1_mkt_fix1: "/assets/profiles/mkt_pat_fix1.png",
  c1_mkt_fix2: "/assets/profiles/mkt_pat_fix2.png",
  c1_mkt_fix3: "/assets/profiles/mkt_pat_fix3.png",
  c1_mkt_fix4: "/assets/profiles/mkt_pat_fix4.png",
  c2_af_mp_1s1f: "/assets/profiles/af_pat_1s1f.png",
  c2_af_mp_ds2: "/assets/profiles/af_pat_ds2.png",
  c2_af_mp_ds4: "/assets/profiles/af_pat_ds4.png",
  c2_af_sen_1t: "/assets/profiles/af_pat_sen_1t.png",
  c2_af_sen_2t: "/assets/profiles/af_pat_sen_2t.png",
  c2_af_sen_4p: "/assets/profiles/af_pat_sen_4p.png",
  c2_af_hung: "/assets/profiles/af_pat_hung.png",
  c2_af_wood_d1: "/assets/profiles/af_pat_wood_d1.png",
  c2_af_wood_d2: "/assets/profiles/af_pat_wood_d2.png",
  c4_af_fold_4_3_1: "/assets/profiles/af_pat_fold_4_3_1.png",
  c4_af_fold_5_5_0: "/assets/profiles/af_pat_fold_5_5_0.png",
};

const ALUMET_MATRIX_PATTERN_RE =
  /^(?:c2_alu|c2_nex_win|c2_nex|c3_alu)_(case|awn|fix)_([1-5])_(plain|top|bot|tb)_card$/;

const ALUMET_FOLDING_MAP: Record<string, string> = {
  fold_alu_3_3_0: "/assets/profiles/alumet_pat_fold_3_3_0.png",
  fold_alu_3_2_1: "/assets/profiles/alumet_pat_fold_3_2_1.png",
  fold_alu_4_2_2: "/assets/profiles/alumet_pat_fold_4_2_2.png",
  fold_alu_4_3_1: "/assets/profiles/alumet_pat_fold_4_3_1.png",
  fold_alu_5_5_0: "/assets/profiles/alumet_pat_fold_5_5_0.png",
  fold_alu_6_5_1: "/assets/profiles/alumet_pat_fold_6_5_1.png",
  fold_alu_6_3_3: "/assets/profiles/alumet_pat_fold_6_3_3.png",
  fold_alu_8_4_4: "/assets/profiles/alumet_pat_fold_8_4_4.png",
};

const ALUMET_ICONIQ_DOOR_MAP: Record<string, string> = {
  c3_alu_d1_card: "/assets/profiles/alumet_pat_door_1_glass.png",
  c3_alu_d1_louver_card: "/assets/profiles/alumet_pat_door_1_louver.png",
  c3_alu_d1_louver_frame_card: "/assets/profiles/alumet_pat_door_1_louver_frame.png",
  c3_alu_d1_side1_card: "/assets/profiles/alumet_pat_door_1_side1.png",
  c3_alu_d2_card: "/assets/profiles/alumet_pat_door_2_glass.png",
  c3_alu_d2_louver_card: "/assets/profiles/alumet_pat_door_2_louver.png",
  c3_alu_d2_louver_frame_card: "/assets/profiles/alumet_pat_door_2_louver_frame.png",
  c3_alu_d2_top_card: "/assets/profiles/alumet_pat_door_2_top.png",
  c3_alu_d2_arch_card: "/assets/profiles/alumet_pat_door_2_arch.png",
  c3_alu_d2_louver_side2_glass_card: "/assets/profiles/alumet_pat_door_2_louver_side2_glass.png",
  c3_alu_d2_louver_side2_louver_card: "/assets/profiles/alumet_pat_door_2_louver_side2_louver.png",
};

const ALUMET_EXISTING_WINDOW_MAP: Record<string, string> = {
  c2_alu_win1_card: "/assets/profiles/alumet_pat_case_1.png",
  c2_alu_win3_card: "/assets/profiles/alumet_pat_case_2_top.png",
  c2_alu_win4_card: "/assets/profiles/alumet_pat_awn_1.png",
  c2_alu_win5_card: "/assets/profiles/alumet_pat_awn_1_top.png",
  c2_alu_win6_card: "/assets/profiles/alumet_pat_awn_2.png",
  c2_alu_win7_card: "/assets/profiles/alumet_pat_awn_2_top.png",
  c3_alu_case1_card: "/assets/profiles/alumet_pat_case_1.png",
  c3_alu_case2_card: "/assets/profiles/alumet_pat_case_2.png",
  c3_alu_awn1_card: "/assets/profiles/alumet_pat_awn_1.png",
  c3_alu_awn1_bot_card: "/assets/profiles/alumet_pat_awn_1_bot.png",
};

const CAT5_SHOWER_RE = /^c5_(?:vvp|rp)_shw_(\d{2})$/;
const CAT5_FRAMELESS_RE = /^c5_(?:vvp|rp)_fl_(\d{2})$/;

const ALUPRO_PATTERN_MAP: Record<string, string> = {
  c1_pat_s2_alt: "a904cb71.jpg",
  c1_pat_s2_1s1f: "3bb7c69d.jpg",
  c1_pat_s4_ctr: "81a32f99.jpg",
  c1_dis_s3: "997344be.jpg",
  c1_dis_s2_top: "4851fb2f.jpg",
  c1_dis_s2_bot: "5f060704.jpg",
  c1_dis_s4_top: "e01d9a3c.jpg",
  c1_dis_s4_bot: "1c592a0a.jpg",
  c1_pat_swing1: "00cbc1f0.jpg",
  c1_pat_swing2: "e459ae73.jpg",
  c1_pat_hang1: "af555d3f.jpg",
  c1_pat_hang2: "7fb8f856.jpg",
  c1_pat_union_case1: "0562291f.jpg",
  c1_pat_union_awn1: "25bbcc1d.jpg",
  c2_orm_s2_card: "61da261f.jpg",
  c2_orm_s2_top_card: "55897df1.jpg",
  c2_orm_s2_bot_card: "63a60679.jpg",
  c2_orm_s4_card: "bc74cbc4.jpg",
  c2_orm_s4_top_card: "29ab3d7e.jpg",
  c2_orm_s4_bot_card: "7872883f.jpg",
  c2_orm_case1_card: "342e816a.jpg",
  c2_orm_case1_bot_card: "c7505506.jpg",
  c2_orm_case_div2_card: "90711251.jpg",
  c2_orm_case_div3_card: "00ccc560.jpg",
  c2_orm_case_div4_card: "a702f864.jpg",
  c2_orm_fix1_card: "e64abb40.jpg",
  c2_orm_wood1_card: "8c564636.jpg",
  c2_orm_wood2_dis: "f2bf4fa9.jpg",
  c2_sch_200_001_card: "bfe7044c.jpg",
  c2_sch_200_002_card: "f87fd060.jpg",
  c2_sch_200_004_card: "7d096fe0.jpg",
  c2_sch_200_005_card: "154674a6.jpg",
  c2_sch_200_006_card: "5fb2b4c8.jpg",
  c2_sch_200_008_card: "39dc2632.jpg",
  c2_sch_200_010_card: "fc078f66.jpg",
  c2_sch_200_011_card: "deec135b.jpg",
  c2_sch_200_012_card: "aebcd90c.jpg",
  c2_sch_250_002_card: "d5b3dfd9.jpg",
  c2_sch_250_004_card: "006725a9.jpg",
  c2_sch_260_001_card: "0817aa78.jpg",
  c2_sch_260_cm_card: "2f27a152.jpg",
  c2_sch_260_fm_card: "2f27a152.jpg",
  c2_sch_260_nm_card: "2f27a152.jpg",
  c2_alu_s2_card: "f0d15bde_alumet.jpg",
  c2_alu_s2_top_card: "87706021_alumet.jpg",
  c2_alu_s3_card: "917e9bf7_alumet.jpg",
  c2_alu_s4_card: "b9c4f8cd_alumet.jpg",
  c2_alu_s4_top_card: "049b418b_alumet.jpg",
  c2_alu_win1_card: "a88b6035_alumet.jpg",
  c2_alu_win3_card: "e72cf3ab_alumet.jpg",
  c2_alu_win4_card: "b99e79f9_alumet.jpg",
  c2_alu_win5_card: "f0620f34_alumet.jpg",
  c2_alu_win6_card: "6df2f896_alumet.jpg",
  c2_alu_win7_card: "f9cc52c6_alumet.jpg",
  c2_alu_d1_card: "9b7d3310_alumet.jpg",
  c2_alu_d2_card: "b28beb46_alumet.jpg",
  c2_alu_fix1_dis: "5f199020_alumet.jpg",
  c2_alu_fix2_dis: "5af6fc91_alumet.jpg",
  c2_alu_fix3_dis: "15e52c7a_alumet.jpg",
  c2_sp_s2_card: "b8b056f7.jpg",
  c2_sp_s4_card: "bba96a71.jpg",
  c2_sp_s3_card: "6749245c.jpg",
  c2_sp_s2_sec_card: "b8b056f7.jpg",
  c2_sp_case1_card: "1aebc617.jpg",
  c2_sp_awn1_card: "82f682d3.jpg",
  c2_uai_s2_card: "e554677d.jpg",
  c2_uai_s3_dis: "324d6768.jpg",
  c2_uai_s4_card: "56db8c72.jpg",
  c2_uai_24_1: "3f4fcec5.jpg",
  c2_uai_24_2: "42ddf5b9.jpg",
  c2_uai_24_3: "f77ecc4b.jpg",
  c2_uai_25_4: "5f285bdb.jpg",
  c2_uai_25_5: "7d85a3e9.jpg",
  c3_orm_s2_card: "ce7b3a68.jpg",
  c3_orm_s3_card: "eccdf8be.jpg",
  c3_orm_s4_ctr_card: "a3318e1c.jpg",
  c3_orm_s4_1w_card: "9ece215d.jpg",
  c3_orm_case1_card: "8c564636.jpg",
  c3_orm_case2_dis: "8696a111.jpg",
  c3_orm_awn1_card: "6ec8da57.jpg",
  c3_orm_awn2_dis: "90711251.jpg",
  c3_fuji_s2_card: "202710cd.jpg",
  c3_fuji_s3_card: "0dd83353.jpg",
  c3_fuji_s4_ctr_card: "4937b537.jpg",
  c3_fuji_4t_int_card: "554f9e91.jpg",
  c3_fuji_5t_int_card: "ae298906.jpg",
  c3_fuji_s4_2t_card: "4937b537.jpg",
  c3_fuji_s4_3t_card: "4937b537.jpg",
  c3_fuji_s5_card: "ae298906.jpg",
  c3_fuji_w1_card: "043654bd.jpg",
  c3_fuji_w2_card: "32186cba.jpg",
  c3_fuji_w1_mosq_card: "4f6d7e4b.jpg",
  c3_fuji_w1_bot_card: "3ed72713.jpg",
  c3_fuji_w2_bot_card: "c6cb95a9.jpg",
  c3_fuji_d_dis1: "ce1d29e1.jpg",
  c3_fuji_f_dis1: "d0cee69d.jpg",
  c3_fuji_f_dis2: "97ac5bc4.jpg",
  c3_fuji_f_dis3: "c6c20ff5.jpg",
  c3_fuji_f_dis4: "d3fb2512.jpg",
  c3_alu_s2_card: "1456f049_iconiq.jpg",
  c3_alu_s2_in_mosq_card: "959cdeda_iconiq.jpg",
  c3_alu_s2_top_card: "87706021_iconiq.jpg",
  c3_alu_s3_card: "d6bf006e_iconiq.jpg",
  c3_alu_s4_ctr_card: "7e3689ce_iconiq.jpg",
  c3_alu_s4_ctr_top_card: "a12009a5_iconiq.jpg",
  c3_alu_awn1_card: "b99e79f9_iconiq.jpg",
  c3_alu_awn1_bot_card: "f68d6c4d_iconiq.jpg",
  c3_alu_case1_card: "a88b6035_iconiq.jpg",
  c3_alu_d1_card: "9b7d3310_iconiq.jpg",
  c3_alu_d2_card: "b28beb46_iconiq.jpg",
  c3_alu_fix1_dis: "5f199020_iconiq.jpg",
  c3_alu_fix2_dis: "5af6fc91_iconiq.jpg",
  c3_sp_s2_2t_card: "3596c0d4.jpg",
  c3_sp_s4_2t_card: "f39f3c55.jpg",
  c3_sp_s2_3t_45_card: "3596c0d4.jpg",
  c3_sp_s3_3t_euro_card: "1ad1735c.jpg",
  c3_sp_s4_3t_45_card: "f39f3c55.jpg",
  c3_sp_s4_4t_card: "f39f3c55.jpg",
  c3_sp_s2_3t_sec_card: "3596c0d4.jpg",
  c3_sp_s4_3t_sec_card: "f39f3c55.jpg",
  c3_sp_90_s2_card: "3596c0d4.jpg",
  c3_sp_90_s3_card: "1ad1735c.jpg",
  c3_sp_90_s4_card: "f39f3c55.jpg",
  c3_sp_win2_card: "85f53c86.jpg",
  c3_sp_w_sec1_dis: "1aebc617.jpg",
  c3_sp_w_sec2_dis: "85f53c86.jpg",
  c3_sp_w_sec3_dis: "82f682d3.jpg",
  c3_sp_w_fix_dis: "00f96695.jpg",
  c3_sp_door1_card: "8cbeb86e.jpg",
  c3_sp_door2_card: "c8dd15a4.jpg",
  c3_af_s2_card: "af_euro_sld_2.jpg",
  c3_af_s3_card: "af_euro_sld_3.jpg",
  c3_af_s4_ctr_card: "af_euro_sld_4.jpg",
  c3_af_s4_std_card: "33edd127.jpg",
  c3_af_s6_ctr_card: "af_euro_sld_6.jpg",
  c3_af_s4_flush_card: "33edd127.jpg",
  c3_af_w1_card: "af_case_1.jpg",
  c3_af_w1_top_card: "af_case_1_top.jpg",
  c3_af_case2_card: "af_case_2.jpg",
  c3_af_case2_top_card: "af_case_2_top.jpg",
  c3_af_awn2_card: "af_awn_2.jpg",
  c3_af_awn2_top_card: "af_awn_2_top.jpg",
  "fold_orm90_4-3-1": "98d37d65.jpg",
  "fold_orm90_4-2-2": "e7ba9b17.jpg",
  "fold_orm90_6-5-1": "d7f6944a.jpg",
  "fold_orm90_6-3-3": "383714af.jpg",
  "fold_orm90_8-4-4": "21d70a14.jpg",
  "fold_orm101_4-3-1": "98d37d65.jpg",
  "fold_orm101_4-2-2": "e7ba9b17.jpg",
  "fold_orm101_6-5-1": "d7f6944a.jpg",
  "fold_orm101_6-3-3": "383714af.jpg",
  "fold_orm101_8-4-4": "21d70a14.jpg",
  fold_fuji_std_2_2_0: "7143cd69.jpg",
  fold_fuji_std_3_3_0: "d8e012ec.jpg",
  fold_fuji_std_3_2_1: "5305c1ec.jpg",
  fold_fuji_std_4_4_0: "6d2298d6.jpg",
  fold_fuji_std_4_3_1: "1711f24f.jpg",
  fold_fuji_std_4_2_2: "4c45eb01.jpg",
  fold_fuji_std_5_5_0: "64a674d1.jpg",
  fold_fuji_std_5_4_1: "8768e5ee.jpg",
  fold_fuji_std_5_3_2: "cbf6f7ec.jpg",
  fold_fuji_std_6_6_0: "93cd7695.jpg",
  fold_fuji_std_6_5_1: "6edb325d.jpg",
  fold_fuji_std_6_3_3: "5ebcc411.jpg",
  fold_fuji_std_7_7_0: "b20afcfb.jpg",
  fold_fuji_std_7_6_1: "f7980316.jpg",
  fold_fuji_std_7_4_3: "db403f28.jpg",
  fold_fuji_std_8_4_4: "487a17b0.jpg",
  fold_fuji_u_2_2_0: "7143cd69.jpg",
  fold_fuji_u_3_3_0: "d8e012ec.jpg",
  fold_fuji_u_3_2_1: "5305c1ec.jpg",
  fold_fuji_u_4_4_0: "6d2298d6.jpg",
  fold_fuji_u_4_3_1: "1711f24f.jpg",
  fold_fuji_u_4_2_2: "4c45eb01.jpg",
  fold_fuji_u_5_5_0: "64a674d1.jpg",
  fold_fuji_u_5_4_1: "8768e5ee.jpg",
  fold_fuji_u_5_3_2: "cbf6f7ec.jpg",
  fold_fuji_u_6_6_0: "93cd7695.jpg",
  fold_fuji_u_6_5_1: "6edb325d.jpg",
  fold_fuji_u_6_3_3: "5ebcc411.jpg",
  fold_fuji_u_7_7_0: "b20afcfb.jpg",
  fold_fuji_u_7_6_1: "f7980316.jpg",
  fold_fuji_u_7_4_3: "db403f28.jpg",
  fold_fuji_u_8_4_4: "487a17b0.jpg",
  c4_sch_2l_card: "ec69d3f4.jpg",
  c4_sch_3_3l_card: "17501e5a.jpg",
  c4_sch_4_1l3r_card: "839f70a3.jpg",
  c4_sch_4_2l2r_card: "ab398beb.jpg",
  c4_sch_4_4l_card: "db3b9e28.jpg",
  c4_sch_5_4l1r_card: "8215e25a.jpg",
  "fold_sp_3-3-0": "0cef9b04.jpg",
  "fold_sp_4-3-1": "87446d25.jpg",
  "fold_sp_4-2-2": "d9300585.jpg",
  "fold_sp_4-4-0": "d6d4b873.jpg",
  "fold_sp_5-5-0": "b8e80b98.jpg",
  "fold_sp_6-5-1": "824f6002.jpg",
  "fold_sp_6-3-3": "03edd925.jpg",
  "fold_sp_8-4-4": "56062c8a.jpg",
  fold_alu_3_2_1: "6b75fea1_alumet.jpg",
  fold_alu_3_3_0: "ed3d5d15_alumet.jpg",
  fold_alu_4_2_2: "0795dfff_alumet.jpg",
  fold_alu_4_3_1: "cfc8cd51_alumet.jpg",
  fold_alu_6_5_1: "7b267806_alumet.jpg",
  fold_alu_6_3_3: "c46fea5e_alumet.jpg",
  c2_af_mp_s2: "af_sld_2.jpg",
  c2_af_mp_s2_top: "af_sld_2_top.jpg",
  c2_af_mp_s2_bot: "af_sld_2_bot.jpg",
  c2_af_mp_s2_tb: "af_sld_2_tb.jpg",
  c2_af_mp_s3: "af_sld_3.jpg",
  c2_af_mp_s4: "af_sld_4.jpg",
  c2_af_mp_s4_top: "af_sld_4_top.jpg",
  c2_af_mp_s4_bot: "af_sld_4_bot.jpg",
  c2_af_mp_s4_tb: "af_sld_4_tb.jpg",
  c2_af_mp_s6: "af_sld_6.jpg",
  c2_af_mp_s6_louver: "af_sld_6_louver.jpg",
  c2_af_mp_awn1: "af_awn_1.jpg",
  c2_af_mp_awn1_top: "af_awn_1_top.jpg",
  c2_af_mp_awn1_bot: "af_awn_1_bot.jpg",
  c2_af_mp_awn1_tb: "af_awn_1_tb.jpg",
  c2_af_mp_awn2: "af_awn_2.jpg",
  c2_af_mp_awn2_top: "af_awn_2_top.jpg",
  c2_af_mp_awn2_bot: "af_awn_2_bot.jpg",
  c2_af_mp_awn3: "af_awn_3.jpg",
  c2_af_mp_awn3_top: "af_awn_3_top.jpg",
  c2_af_mp_awn3_bot: "af_awn_3_bot.jpg",
  c2_af_mp_awn3_tb: "af_awn_3_tb.jpg",
  c2_af_mp_awn4: "af_awn_4.jpg",
  c2_af_mp_awn4_top: "af_awn_4_top.jpg",
  c2_af_mp_awn4_bot: "af_awn_4_bot.jpg",
  c2_af_mp_awn4_tb: "af_awn_4_tb.jpg",
  c2_af_mp_awn5: "af_awn_5.jpg",
  c2_af_mp_awn5_top: "af_awn_5_top.jpg",
  c2_af_mp_awn5_bot: "af_awn_5_bot.jpg",
  c2_af_mp_awn5_tb: "af_awn_5_tb.jpg",
  c2_af_mp_case1: "af_case_1.jpg",
  c2_af_mp_case1_top: "af_case_1_top.jpg",
  c2_af_mp_case1_bot: "af_case_1_bot.jpg",
  c2_af_mp_case1_tb: "af_case_1_tb.jpg",
  c2_af_mp_case2: "af_case_2.jpg",
  c2_af_mp_case2_top: "af_case_2_top.jpg",
  c2_af_mp_case2_bot: "af_case_2_bot.jpg",
  c2_af_mp_case2_tb: "af_case_2_tb.jpg",
  c2_af_mp_case3: "af_case_3.jpg",
  c2_af_mp_case3_top: "af_case_3_top.jpg",
  c2_af_mp_case3_bot: "af_case_3_bot.jpg",
  c2_af_mp_case3_tb: "af_case_3_tb.jpg",
  c2_af_mp_case4: "af_case_4.jpg",
  c2_af_mp_case4_top: "af_case_4_top.jpg",
  c2_af_mp_case4_bot: "af_case_4_bot.jpg",
  c2_af_mp_case4_tb: "af_case_4_tb.jpg",
  c2_af_mp_case5: "af_case_5.jpg",
  c2_af_mp_case5_top: "af_case_5_top.jpg",
  c2_af_mp_case5_bot: "af_case_5_bot.jpg",
  c2_af_mp_case5_tb: "af_case_5_tb.jpg",
  c2_af_mp_fix1: "af_fix_1.jpg",
  c2_af_mp_fix2: "af_fix_2.jpg",
  c2_af_mp_fix3: "af_fix_3.jpg",
  c2_af_mp_fix4: "af_fix_4.jpg",
  c2_af_mp_fix5: "af_fix_5.jpg",
  c2_af_mp_fix1_top: "af_fix_1_top.jpg",
  c2_af_mp_fix2_top: "af_fix_2_top.jpg",
  c2_af_mp_fix3_top: "af_fix_3_top.jpg",
  c2_af_mp_fix4_top: "af_fix_4_top.jpg",
  c2_af_mp_fix5_top: "af_fix_5_top.jpg",
  c2_af_mp_fix_1x3: "af_fix_1x3.jpg",
  c2_af_mp_fix_2x3: "af_fix_2x3.jpg",
  c2_af_mp_fix_3x3: "af_fix_3x3.jpg",
  c2_af_mp_fix_4x3: "af_fix_4x3.jpg",
  c3_af_s2_top_card: "af_sld_2_top.jpg",
  c3_af_s2_bot_card: "af_sld_2_bot.jpg",
  c3_af_s2_tb_card: "af_sld_2_tb.jpg",
  c3_af_s4_top_card: "af_sld_4_top.jpg",
  c3_af_s4_bot_card: "af_sld_4_bot.jpg",
  c3_af_s4_tb_card: "af_sld_4_tb.jpg",
  c3_af_s6_louver_card: "af_sld_6_louver.jpg",
  c3_af_awn1_card: "af_awn_1.jpg",
  c3_af_awn1_top_card: "af_awn_1_top.jpg",
  c3_af_awn1_bot_card: "af_awn_1_bot.jpg",
  c3_af_awn1_tb_card: "af_awn_1_tb.jpg",
  c3_af_awn2_bot_card: "af_awn_2_bot.jpg",
  c3_af_awn3_card: "af_awn_3.jpg",
  c3_af_awn3_top_card: "af_awn_3_top.jpg",
  c3_af_awn3_bot_card: "af_awn_3_bot.jpg",
  c3_af_awn3_tb_card: "af_awn_3_tb.jpg",
  c3_af_awn4_card: "af_awn_4.jpg",
  c3_af_awn4_top_card: "af_awn_4_top.jpg",
  c3_af_awn4_bot_card: "af_awn_4_bot.jpg",
  c3_af_awn4_tb_card: "af_awn_4_tb.jpg",
  c3_af_awn5_card: "af_awn_5.jpg",
  c3_af_awn5_top_card: "af_awn_5_top.jpg",
  c3_af_awn5_bot_card: "af_awn_5_bot.jpg",
  c3_af_awn5_tb_card: "af_awn_5_tb.jpg",
  c3_af_case1_bot_card: "af_case_1_bot.jpg",
  c3_af_case1_tb_card: "af_case_1_tb.jpg",
  c3_af_case2_bot_card: "af_case_2_bot.jpg",
  c3_af_case2_tb_card: "af_case_2_tb.jpg",
  c3_af_case3_card: "af_case_3.jpg",
  c3_af_case3_top_card: "af_case_3_top.jpg",
  c3_af_case3_bot_card: "af_case_3_bot.jpg",
  c3_af_case3_tb_card: "af_case_3_tb.jpg",
  c3_af_case4_card: "af_case_4.jpg",
  c3_af_case4_top_card: "af_case_4_top.jpg",
  c3_af_case4_bot_card: "af_case_4_bot.jpg",
  c3_af_case4_tb_card: "af_case_4_tb.jpg",
  c3_af_case5_card: "af_case_5.jpg",
  c3_af_case5_top_card: "af_case_5_top.jpg",
  c3_af_case5_bot_card: "af_case_5_bot.jpg",
  c3_af_case5_tb_card: "af_case_5_tb.jpg",
  c3_af_fix1_card: "af_fix_1.jpg",
  c3_af_fix2_card: "af_fix_2.jpg",
  c3_af_fix3_card: "af_fix_3.jpg",
  c3_af_fix4_card: "af_fix_4.jpg",
  c3_af_fix5_card: "af_fix_5.jpg",
  c3_af_fix1_top_card: "af_fix_1_top.jpg",
  c3_af_fix2_top_card: "af_fix_2_top.jpg",
  c3_af_fix3_top_card: "af_fix_3_top.jpg",
  c3_af_fix4_top_card: "af_fix_4_top.jpg",
  c3_af_fix5_top_card: "af_fix_5_top.jpg",
  c3_af_fix_1x3_card: "af_fix_1x3.jpg",
  c3_af_fix_2x3_card: "af_fix_2x3.jpg",
  c3_af_fix_3x3_card: "af_fix_3x3.jpg",
  c3_af_fix_4x3_card: "af_fix_4x3.jpg",
  c4_af_fold_2_2_0: "af_fold_2_2_0.jpg",
  c4_af_fold_3_3_0: "af_fold_3_3_0.jpg",
  c4_af_fold_4_2_2: "af_fold_4_2_2.jpg",
  c4_af_fold_6_3_3: "af_fold_6_3_3.jpg",
  c4_af_fold_6_5_1: "af_fold_6_5_1.jpg",
  c4_af_fold_8_4_4: "af_fold_8_4_4.jpg",
  c1_mkt_s3: "mkt_sld_3_3s.jpg",
  c1_mkt_s4_top: "mkt_sld_4_top4.jpg",
  c1_mkt_s4_bot: "mkt_sld_4_bot4.jpg",
  c1_mkt_s2_awn1: "mkt_sld_2s_1a.jpg",
  c1_mkt_s4_top2: "mkt_sld_4_top2.jpg",
  c1_mkt_s4_louv_top3: "mkt_sld_4_louv_top3.jpg",
  c1_mkt_s4_louv: "mkt_sld_4_louv.jpg",
  c1_mkt_s3_grid: "mkt_sld_3_grid.jpg",
  c1_mkt_s3_top3: "mkt_sld_3_top3.jpg",
  c1_mkt_s3_1f2s: "mkt_sld_3_1f2s.jpg",
  c1_mkt_1c_1f_2s: "mkt_sld_1c_1f_2s.jpg",
  c1_mkt_1c_2s_1f_top4: "mkt_sld_1c_2s_1f_top4.jpg",
  c1_mkt_s4_2a_tb: "mkt_sld_4_2a_tb.jpg",
  c1_mkt_swg_01: "mkt_swg_01_d1_1f.jpg",
  c1_mkt_swg_02: "mkt_swg_02_d1_2f.jpg",
  c1_mkt_swg_03: "mkt_swg_03_d1_top.jpg",
  c1_mkt_swg_04: "mkt_swg_04_d1_1f_top2.jpg",
  c1_mkt_swg_05: "mkt_swg_05_d1_2f_top3.jpg",
  c1_mkt_swg_06: "mkt_swg_06_d2_top2.jpg",
  c1_mkt_swg_07: "mkt_swg_07_d2_2f_top4.jpg",
  c1_mkt_swg_08: "mkt_swg_08_d2_mid_top.jpg",
  c1_mkt_swg_09: "mkt_swg_09_d2_1f.jpg",
  c1_mkt_swg_10: "mkt_swg_10_d1_2fr.jpg",
  c1_mkt_swg_11: "mkt_swg_11_d1_3fr.jpg",
  c1_mkt_swg_12: "mkt_swg_12_d1_4fr.jpg",
  c1_mkt_swg_13: "mkt_swg_13_d1_half.jpg",
  c1_mkt_swg_14: "mkt_swg_14_d2_louv_top.jpg",
  c1_mkt_swg_15: "mkt_swg_15_d1_slat_top.jpg",
  c1_mkt_swg_16: "mkt_swg_16_d1_slat.jpg",
  c1_mkt_swg_17: "mkt_swg_17_d1_2f_louv.jpg",
  c1_mkt_swg_18: "mkt_swg_18_d1_halfslat_top.jpg",
  c1_mkt_swg_19: "mkt_swg_19_d2_4f_top.jpg",
  c1_mkt_swg_20: "mkt_swg_20_d1_4f_top.jpg",
  c1_mkt_swg_21: "mkt_swg_21_d1_grid_top.jpg",
  c1_mkt_swg_22: "mkt_swg_22_d2_top1.jpg",
  c1_mkt_auto_01: "mkt_auto_01_d2_louv.jpg",
  c1_mkt_auto_02: "mkt_auto_02_d1_louv.jpg",
  c1_mkt_auto_03: "mkt_auto_03_4p_top3.jpg",
  c1_mkt_auto_04: "mkt_auto_04_4p.jpg",
  c1_mkt_auto_05: "mkt_auto_05_d2_full.jpg",
  c1_mkt_auto_06: "mkt_auto_06_d1_full.jpg",
  c1_mkt_auto_07: "mkt_auto_07_2p_1f1s.jpg",
  c5_vvp_auto_01: "fl_auto_01_2l_d2_3r.jpg",
  c5_vvp_auto_02: "fl_auto_02_2l_d2_2r.jpg",
  c5_vvp_auto_03: "fl_auto_03_1l_d2_1r.jpg",
  c5_vvp_auto_04: "fl_auto_04_1s_1f.jpg",
  c5_vvp_auto_05: "fl_auto_05_1l_d2_4r.jpg",
  c5_rp_auto_01: "fl_auto_01_2l_d2_3r.jpg",
  c5_rp_auto_02: "fl_auto_02_2l_d2_2r.jpg",
  c5_rp_auto_03: "fl_auto_03_1l_d2_1r.jpg",
  c5_rp_auto_04: "fl_auto_04_1s_1f.jpg",
  c5_rp_auto_05: "fl_auto_05_1l_d2_4r.jpg",
};

function resolveAlumetPatternAsset(patternId: string): string {
  const m = ALUMET_MATRIX_PATTERN_RE.exec(patternId);
  if (m) {
    const [, fam, n, mode] = m;
    const suffix = mode === "plain" ? "" : `_${mode}`;
    return `/assets/profiles/alumet_pat_${fam}_${n}${suffix}.png`;
  }

  if (patternId in ALUMET_FOLDING_MAP) {
    return ALUMET_FOLDING_MAP[patternId];
  }
  if (patternId in ALUMET_ICONIQ_DOOR_MAP) {
    return ALUMET_ICONIQ_DOOR_MAP[patternId];
  }
  if (patternId in ALUMET_EXISTING_WINDOW_MAP) {
    return ALUMET_EXISTING_WINDOW_MAP[patternId];
  }

  if (
    patternId.startsWith("c2_alu_") ||
    patternId.startsWith("c2_nex_") ||
    patternId.startsWith("c3_alu_")
  ) {
    if (patternId.endsWith("_s3_1f2s_card")) {
      return "/assets/profiles/alumet_pat_s3_1f2s.png";
    }
    if (patternId.endsWith("_s2_top2_card")) {
      return "/assets/profiles/alumet_pat_s2_top2.png";
    }
    if (patternId.endsWith("_s3_top_card")) {
      return "/assets/profiles/alumet_pat_s4_top4.png";
    }
    if (
      patternId.endsWith("_s4_top_card") ||
      patternId.endsWith("_s4_top4_card") ||
      patternId.endsWith("_s4_ctr_top_card")
    ) {
      return "/assets/profiles/alumet_pat_s4_top4.png";
    }
    if (patternId.endsWith("_s4_arch_card")) {
      return "/assets/profiles/alumet_pat_s4_arch.png";
    }
    if (patternId.endsWith("_s3_1f2s_tb_asym_card")) {
      return "/assets/profiles/alumet_pat_s3_1f2s_tb_asym.png";
    }
    if (patternId.endsWith("_s3_1f2s_tb_card")) {
      return "/assets/profiles/alumet_pat_s3_1f2s_tb.png";
    }
    if (patternId.endsWith("_combo_c2_f3_card")) {
      return "/assets/profiles/alumet_pat_combo_c2_f3.png";
    }
    if (patternId.endsWith("_combo_c2_f3_bot_card")) {
      return "/assets/profiles/alumet_pat_combo_c2_f3_bot.png";
    }
    if (patternId === "c2_alu_s2_card" || patternId === "c3_alu_s2_card") {
      return "/assets/profiles/alumet_pat_s2.png";
    }
    if (patternId === "c2_alu_s2_top_card" || patternId === "c3_alu_s2_top_card") {
      return "/assets/profiles/alumet_pat_s2_top1.png";
    }
    if (patternId === "c2_alu_s3_card" || patternId === "c3_alu_s3_card") {
      return "/assets/profiles/alumet_pat_s3_all.png";
    }
    if (patternId === "c2_alu_s4_card" || patternId === "c3_alu_s4_ctr_card") {
      return "/assets/profiles/alumet_pat_s4.png";
    }
  }

  return "";
}

function resolveCat5PatternAsset(patternId: string): string {
  const mShw = CAT5_SHOWER_RE.exec(patternId);
  if (mShw) {
    return `/assets/profiles/shower_${mShw[1]}.png`;
  }
  const mFl = CAT5_FRAMELESS_RE.exec(patternId);
  if (mFl) {
    return `/assets/profiles/frameless_${mFl[1]}.png`;
  }
  return "";
}

const SAFE_RELATIVE_ASSET_RE = /^\/(?:assets|downloads)\/[A-Za-z0-9._/-]+$/;
const SAFE_RASTER_DATA_URI_RE =
  /^data:image\/(?:jpeg|jpg|png|webp);base64,[A-Za-z0-9+/=]+$/i;
const MAX_RASTER_DATA_URI_LENGTH = 450_000;

/**
 * Normalizes and validates an image URL for safe rendering in Web ERP & A4 Print PDF.
 * - Converts `assets/...` -> `/assets/...`
 * - Preserves safe `/assets/...`, `/downloads/...`, `http(s)://...`, and bounded raster `data:image/{jpeg,png,webp};base64,...` URLs
 * - Rejects `javascript:`, `vbscript:`, non-raster `data:` (including SVG/HTML), `file:`, Android device file paths,
 *   protocol-relative `//...`, control characters, and `..` path traversal.
 */
export function normalizeWebImageUrl(raw?: string | null): string {
  if (typeof raw !== "string") return "";
  const cleaned = raw.trim().replace(/\\/g, "/");
  if (!cleaned) return "";
  if (/[\u0000-\u001f\u007f]/.test(cleaned)) return "";

  const lower = cleaned.toLowerCase();
  if (lower.startsWith("data:")) {
    if (
      cleaned.length <= MAX_RASTER_DATA_URI_LENGTH &&
      SAFE_RASTER_DATA_URI_RE.test(cleaned)
    ) {
      return cleaned;
    }
    return "";
  }

  if (cleaned.includes("..")) return "";

  if (
    lower.startsWith("javascript:") ||
    lower.startsWith("vbscript:") ||
    lower.startsWith("file:")
  ) {
    return "";
  }

  if (cleaned.startsWith("assets/")) {
    const candidate = `/${cleaned}`;
    return SAFE_RELATIVE_ASSET_RE.test(candidate) ? candidate : "";
  }

  if (cleaned.startsWith("/assets/") || cleaned.startsWith("/downloads/")) {
    return SAFE_RELATIVE_ASSET_RE.test(cleaned) ? cleaned : "";
  }

  if (lower.startsWith("https://") || lower.startsWith("http://")) {
    try {
      const parsed = new URL(cleaned);
      if (parsed.protocol === "https:" || parsed.protocol === "http:") {
        return parsed.toString();
      }
    } catch {
      return "";
    }
  }

  return "";
}

const ALU_FOLDING_FALLBACK_RE = /^fold_alu_(\d+)_(\d+)_(\d+)$/;
const FUJI_FOLDING_FALLBACK_RE = /^fold_fuji_(?:std|u)_(\d+)_(\d+)_(\d+)$/;
const ORM_FOLDING_FALLBACK_RE = /^fold_(?:orm90|orm101)_(\d+)-(\d+)-(\d+)$/;
const SP_FOLDING_FALLBACK_RE = /^fold_sp_(\d+)-(\d+)-(\d+)$/;

const EXTENDED_BUILTIN_PATTERN_FALLBACKS: Record<string, string> = {
  c2_orm_case1_top_card: "/assets/profiles/orm_pat_case_1_top.png",
  c2_sp_case1_top_card: "/assets/profiles/sp_pat_case_1_top.png",
  c3_sp_win1_top_card: "/assets/profiles/sp_pat_case_1_top.png",
  c3_sp_win2_top_card: "/assets/profiles/sp_pat_case_2_top.png",
  c2_sp_awn1_top_card: "/assets/profiles/sp_pat_awn_1_top.png",
  c2_uai_s6_card: "/assets/profiles/uai_pat_s6.png",
  c3_fuji_s2_1s1f_card: "/assets/profiles/fuji_pat_s2_1s1f.png",
  c3_sp_90_s2_top_card: "/assets/profiles/sp_pat_s2_top.png",
  c3_sp_90_s3_top_card: "/assets/profiles/sp_pat_s3_top.png",
  c3_sp_90_s4_top_card: "/assets/profiles/sp_pat_s4_top.png",
  c3_alu_s4_1w_card: "/assets/profiles/alumet_pat_s4_1w.png",
  c3_alu_s4_1w_top_card: "/assets/profiles/alumet_pat_s4_1w_top.png",
  c2_alu_corner22_card: "/assets/profiles/alumet_pat_corner_22.png",
  c2_alu_corner23_card: "/assets/profiles/alumet_pat_corner_23.png",
  c2_alu_corner32_card: "/assets/profiles/alumet_pat_corner_32.png",
  c2_alu_corner33_card: "/assets/profiles/alumet_pat_corner_33.png",
  fold_sp_corner_1: "/assets/profiles/sp_pat_corner_22.png",
  fold_sp_corner_2: "/assets/profiles/sp_pat_corner_33.png",
  c4_sch_3_1l2r_card: "/assets/profiles/sch_pat_fold_3_1_2.png",
};

function resolveExtendedBuiltInPatternFallback(patternId: string): string {
  if (patternId in EXTENDED_BUILTIN_PATTERN_FALLBACKS) {
    return EXTENDED_BUILTIN_PATTERN_FALLBACKS[patternId];
  }
  const ma = ALU_FOLDING_FALLBACK_RE.exec(patternId);
  if (ma) {
    return `/assets/profiles/alumet_pat_fold_${ma[1]}_${ma[2]}_${ma[3]}.png`;
  }
  const mf = FUJI_FOLDING_FALLBACK_RE.exec(patternId);
  if (mf) {
    return `/assets/profiles/fuji_pat_fold_${mf[1]}_${mf[2]}_${mf[3]}.png`;
  }
  const mo = ORM_FOLDING_FALLBACK_RE.exec(patternId);
  if (mo) {
    return `/assets/profiles/orm_pat_fold_${mo[1]}_${mo[2]}_${mo[3]}.png`;
  }
  const ms = SP_FOLDING_FALLBACK_RE.exec(patternId);
  if (ms) {
    return `/assets/profiles/sp_pat_fold_${ms[1]}_${ms[2]}_${ms[3]}.png`;
  }
  return "";
}

/**
 * Resolves a patternId (e.g. `c2_nex_s4_card`, `c2_alu_s2_card`, `c1_mkt_s3`, `c5_vvp_shw_01`)
 * to its mirrored static elevation diagram URL under `/assets/...`.
 */
export function resolveWebPatternImage(patternId?: string | null): string {
  const id = typeof patternId === "string" ? patternId.trim() : "";
  if (!id) return "";

  if (id in CUSTOM_PATTERN_OVERRIDES) {
    return CUSTOM_PATTERN_OVERRIDES[id];
  }

  const cat5 = resolveCat5PatternAsset(id);
  if (cat5) return cat5;

  const alumet = resolveAlumetPatternAsset(id);
  if (alumet) return alumet;

  const mapped = ALUPRO_PATTERN_MAP[id];
  if (mapped) {
    if (mapped.startsWith("assets/") || mapped.startsWith("/assets/")) {
      return normalizeWebImageUrl(mapped);
    }
    return normalizeWebImageUrl(`/assets/alupro/${mapped}`);
  }

  const fallback = resolveExtendedBuiltInPatternFallback(id);
  if (fallback) {
    return normalizeWebImageUrl(fallback);
  }

  return "";
}
