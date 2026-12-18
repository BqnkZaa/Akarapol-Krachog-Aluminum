/**
 * src/lib/studio-asset-map.ts
 * Resolves hardware catalog photos (284 ชุดท้องตลาด / ALUMET / VVP / RP SKUs + 89 legacy codes + 127 Thai keyword rules)
 * and aluminum profile CAD cross-sections (607+ codes across all brands) for Web /formula-studio.
 * Mirrors AluproImageRegistry from toolkit_app/lib/data/alupro_image_registry.dart 1:1.
 */
import { normalizeWebImageUrl } from "./pattern-image-map";

const SAFE_RASTER_DATA_URL_RE =
  /^data:image\/(?:png|jpeg|jpg|webp);base64,[A-Za-z0-9+/=]+$/;

export function sanitizeStudioCustomImageUrl(raw?: string | null): string {
  if (typeof raw !== "string") return "";
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > 450000) return "";
  if (SAFE_RASTER_DATA_URL_RE.test(trimmed)) return trimmed;
  return normalizeWebImageUrl(trimmed);
}

const CATALOG_HARDWARE_IMAGES: Record<string, string> = {
  "AKL-SMBF001": "/assets/hardware/alu_akl_smbf001.jpg",
  "AKL-SMBF002": "/assets/hardware/alu_akl_smbf002.jpg",
  "AKL-SMBF003": "/assets/hardware/alu_akl_smbf003.jpg",
  "AKL-SMBF004": "/assets/hardware/alu_akl_smbf004.jpg",
  "AKL-SMBF005": "/assets/hardware/alu_akl_smbf005.jpg",
  "AKL-SMBF009": "/assets/hardware/alu_akl_smbf009.jpg",
  "AKL-SMBF010": "/assets/hardware/alu_akl_smbf010.jpg",
  "AKL-SMBF013": "/assets/hardware/alu_akl_smbf013.jpg",
  "AKL-SMBF017": "/assets/hardware/alu_akl_smbf017.jpg",
  "AKL-SMBF018": "/assets/hardware/alu_akl_smbf018.jpg",
  "AKL-SMBF019": "/assets/hardware/alu_akl_smbf019.jpg",
  "AKL-SMBF020": "/assets/hardware/alu_akl_smbf020.jpg",
  "AKL-SMBF021": "/assets/hardware/alu_akl_smbf021.jpg",
  "AKL-SMBF022": "/assets/hardware/alu_akl_smbf022.jpg",
  "AKL-SMBF023": "/assets/hardware/alu_akl_smbf023.jpg",
  "AKL-SMBF024": "/assets/hardware/alu_akl_smbf024.jpg",
  "AKL-SMBF025": "/assets/hardware/alu_akl_smbf025.jpg",
  "AKL-SMBF026": "/assets/hardware/alu_akl_smbf026.jpg",
  "AKL-SMBF027": "/assets/hardware/alu_akl_smbf027.jpg",
  "AKL-SMBF028": "/assets/hardware/alu_akl_smbf028.jpg",
  "AKL-SMBF029": "/assets/hardware/alu_akl_smbf029.jpg",
  "AKL-SMBF030": "/assets/hardware/alu_akl_smbf030.jpg",
  "AKL-SMBF031": "/assets/hardware/alu_akl_smbf031.jpg",
  "ACF-EUCA001": "/assets/hardware/alu_acf_euca001.jpg",
  "AKL-EUCA002": "/assets/hardware/alu_akl_euca002.jpg",
  "AKL-EUCA003": "/assets/hardware/alu_akl_euca003.jpg",
  "AKL-EUCA004": "/assets/hardware/alu_akl_euca004.jpg",
  "AKL-EUCA005": "/assets/hardware/alu_akl_euca005.jpg",
  "AKL-EUCA006": "/assets/hardware/alu_akl_euca006.jpg",
  "AKL-EUCA007": "/assets/hardware/alu_akl_euca007.jpg",
  "ACF-EUCA014": "/assets/hardware/alu_acf_euca014.jpg",
  "ACF-EUCA017": "/assets/hardware/alu_acf_euca017.jpg",
  "ACF-EUCA018": "/assets/hardware/alu_acf_euca018.jpg",
  "AKL-EUCA019": "/assets/hardware/alu_akl_euca019.jpg",
  "AKL-EUCA020": "/assets/hardware/alu_akl_euca020.jpg",
  "AKL-EUCA021": "/assets/hardware/alu_akl_euca021.jpg",
  "AKL-EUCA023": "/assets/hardware/alu_akl_euca023.jpg",
  "AKL-EUCA024": "/assets/hardware/alu_akl_euca024.jpg",
  "AKL-EUCA025": "/assets/hardware/alu_akl_euca025.jpg",
  "AKL-EUCA026": "/assets/hardware/alu_akl_euca026.jpg",
  "AKL-EUCA027": "/assets/hardware/alu_akl_euca027.jpg",
  "AKL-EUCA028": "/assets/hardware/alu_akl_euca028.jpg",
  "AKL-EUCA029": "/assets/hardware/alu_akl_euca029.jpg",
  "AKL-EUCA030": "/assets/hardware/alu_akl_euca030.jpg",
  "ACF-EUCA031": "/assets/hardware/alu_acf_euca031.jpg",
  "ACF-EUCA032": "/assets/hardware/alu_acf_euca032.jpg",
  "AAL-EUCA034": "/assets/hardware/alu_aal_euca034.jpg",
  "ACF-EUCA035": "/assets/hardware/alu_acf_euca035.jpg",
  "ACF-EUCA036": "/assets/hardware/alu_acf_euca036.jpg",
  "ACF-EUCA037": "/assets/hardware/alu_acf_euca037.jpg",
  "ACF-EUCA038": "/assets/hardware/alu_acf_euca038.jpg",
  "ACF-EUCA039": "/assets/hardware/alu_acf_euca039.jpg",
  "ACF-EUCA040": "/assets/hardware/alu_acf_euca040.jpg",
  "ACF-EUCA041": "/assets/hardware/alu_acf_euca041.jpg",
  "ACF-EUCA042": "/assets/hardware/alu_acf_euca042.jpg",
  "ACF-EUCA044": "/assets/hardware/alu_acf_euca044.jpg",
  "ACF-EUCA045": "/assets/hardware/alu_acf_euca045.jpg",
  "ACF-EUCA046": "/assets/hardware/alu_acf_euca046.jpg",
  "ACF-EUCA047": "/assets/hardware/alu_acf_euca047.jpg",
  "ACF-EUCA048": "/assets/hardware/alu_acf_euca048.jpg",
  "ACF-EUCA049": "/assets/hardware/alu_acf_euca049.jpg",
  "ACF-EUCA050": "/assets/hardware/alu_acf_euca050.jpg",
  "AKL-EUCA051": "/assets/hardware/alu_akl_euca051.jpg",
  "AKL-EUCA053": "/assets/hardware/alu_akl_euca053.jpg",
  "ACF-EUCA056": "/assets/hardware/alu_acf_euca056.jpg",
  "ACF-EUCA057": "/assets/hardware/alu_acf_euca057.jpg",
  "AKL-EUCA058": "/assets/hardware/alu_akl_euca058.jpg",
  "AKL-EUCA059": "/assets/hardware/alu_akl_euca059.jpg",
  "ACF-EUCA060": "/assets/hardware/alu_acf_euca060.jpg",
  "ACF-EUCA061": "/assets/hardware/alu_acf_euca061.jpg",
  "AKL-EUCA062X": "/assets/hardware/alu_akl_euca062x.jpg",
  "AKL-EUCA064": "/assets/hardware/alu_akl_euca064.jpg",
  "AGU-EUCA055": "/assets/hardware/alu_agu_euca055.jpg",
  "ACF-EUOP001": "/assets/hardware/alu_acf_euop001.jpg",
  "ACF-EUOP002": "/assets/hardware/alu_acf_euop002.jpg",
  "ACF-EUOP003": "/assets/hardware/alu_acf_euop003.jpg",
  "ACF-EUOP004": "/assets/hardware/alu_acf_euop004.jpg",
  "AKL-EUOP006": "/assets/hardware/alu_akl_euop006.jpg",
  "ACF-EUOP007": "/assets/hardware/alu_acf_euop007.jpg",
  "ACF-EUOP008": "/assets/hardware/alu_acf_euop008.jpg",
  "AAL-EUCA065": "/assets/hardware/alu_aal_euca065.jpg",
  "ACF-EUCA066": "/assets/hardware/alu_acf_euca066.jpg",
  "AAL-MTSL001": "/assets/hardware/alu_aal_mtsl001.jpg",
  "AAL-MTSL002": "/assets/hardware/alu_aal_mtsl002.jpg",
  "AAL-MTSL004": "/assets/hardware/alu_aal_mtsl004.jpg",
  "AAL-MTSL005": "/assets/hardware/alu_aal_mtsl005.jpg",
  "AAL-MTSL006": "/assets/hardware/alu_aal_mtsl006.jpg",
  "AAL-MTSL007": "/assets/hardware/alu_aal_mtsl007.jpg",
  "AAL-MTSL024": "/assets/hardware/alu_aal_mtsl024.jpg",
  "AKL-MTSL025": "/assets/hardware/alu_akl_mtsl025.jpg",
  "AKL-MTSL026": "/assets/hardware/alu_akl_mtsl026.jpg",
  "AKL-MTSL027": "/assets/hardware/alu_akl_mtsl027.jpg",
  "AKL-MTSL028": "/assets/hardware/alu_akl_mtsl028.jpg",
  "AKL-MTSL030": "/assets/hardware/alu_akl_mtsl030.jpg",
  "AKL-MTSL031": "/assets/hardware/alu_akl_mtsl031.jpg",
  "AAL-MTSL032": "/assets/hardware/alu_aal_mtsl032.jpg",
  "ASP-MTSL035": "/assets/hardware/alu_asp_mtsl035.jpg",
  "AKL-MTSL036": "/assets/hardware/alu_akl_mtsl036.jpg",
  "AKL-MTSL037": "/assets/hardware/alu_akl_mtsl037.jpg",
  "ADC-MTSL038": "/assets/hardware/alu_adc_mtsl038.jpg",
  "ADC-MTSL039": "/assets/hardware/alu_adc_mtsl039.jpg",
  "AAL-MTSL040": "/assets/hardware/alu_aal_mtsl040.jpg",
  "ACF-MTSL041": "/assets/hardware/alu_acf_mtsl041.jpg",
  "AGU-MTSL042": "/assets/hardware/alu_agu_mtsl042.jpg",
  "AGU-MTSL043": "/assets/hardware/alu_agu_mtsl043.jpg",
  "AGU-MTSL044": "/assets/hardware/alu_agu_mtsl044.jpg",
  "AGU-MTSL046": "/assets/hardware/alu_agu_mtsl046.jpg",
  "AHD-ICSL047": "/assets/hardware/alu_ahd_icsl047.jpg",
  "AHD-MTSL048": "/assets/hardware/alu_ahd_mtsl048.jpg",
  "AHD-MTSL049": "/assets/hardware/alu_ahd_mtsl049.jpg",
  "AHD-ICSL050": "/assets/hardware/alu_ahd_icsl050.jpg",
  "AHD-ICSL051": "/assets/hardware/alu_ahd_icsl051.jpg",
  "ASP-ICSL052": "/assets/hardware/alu_asp_icsl052.jpg",
  "AAL-ICSL053": "/assets/hardware/alu_aal_icsl053.jpg",
  "ACF-ICSL054": "/assets/hardware/alu_acf_icsl054.jpg",
  "ACF-MTSL055": "/assets/hardware/alu_acf_mtsl055.jpg",
  "ACF-MTSL056": "/assets/hardware/alu_acf_mtsl056.jpg",
  "ACF-MTSL057": "/assets/hardware/alu_acf_mtsl057.jpg",
  "ACF-MTSL058": "/assets/hardware/alu_acf_mtsl058.jpg",
  "AAL-MTSL059": "/assets/hardware/alu_aal_mtsl059.jpg",
  "ATP-MTSL060": "/assets/hardware/alu_atp_mtsl060.jpg",
  "AAL-MTSL061": "/assets/hardware/alu_aal_mtsl061.jpg",
  "AKL-MTSL062": "/assets/hardware/alu_akl_mtsl062.jpg",
  "AAL-SMSL018": "/assets/hardware/alu_aal_smsl018.jpg",
  "AKL-MTAL001X": "/assets/hardware/alu_akl_mtal001x.jpg",
  "AKL-MTAL002X": "/assets/hardware/alu_akl_mtal002x.jpg",
  "AKL-MTAL003X": "/assets/hardware/alu_akl_mtal003x.jpg",
  "AKL-MTAL004X": "/assets/hardware/alu_akl_mtal004x.jpg",
  "AKL-MTAL005X": "/assets/hardware/alu_akl_mtal005x.jpg",
  "AKL-MTAL006X": "/assets/hardware/alu_akl_mtal006x.jpg",
  "AKL-MTAL007X": "/assets/hardware/alu_akl_mtal007x.jpg",
  "AKL-MTAL008X": "/assets/hardware/alu_akl_mtal008x.jpg",
  "AKL-MTAL009X": "/assets/hardware/alu_akl_mtal009x.jpg",
  "FC 34": "/assets/hardware/vvp_fc_34.jpg",
  "OC 35": "/assets/hardware/vvp_oc_35.jpg",
  "FC 49": "/assets/hardware/vvp_fc_49.jpg",
  "FT 10": "/assets/hardware/vvp_ft_10.jpg",
  "FT 20": "/assets/hardware/vvp_ft_20.jpg",
  "FT 22": "/assets/hardware/vvp_ft_22.jpg",
  "FT 30": "/assets/hardware/vvp_ft_30.jpg",
  "AT 190": "/assets/hardware/vvp_at_190.jpg",
  "FT 40": "/assets/hardware/vvp_ft_40.jpg",
  "FT 41": "/assets/hardware/vvp_ft_41.jpg",
  "FT 42": "/assets/hardware/vvp_ft_42.jpg",
  "FL 50": "/assets/hardware/vvp_fl_50.jpg",
  "SW 303": "/assets/hardware/vvp_sw_303.jpg",
  "SW 304": "/assets/hardware/vvp_sw_304.jpg",
  "SW 3041": "/assets/hardware/vvp_sw_3041.jpg",
  "SW 3049": "/assets/hardware/vvp_sw_3049.jpg",
  "SW 307": "/assets/hardware/vvp_sw_307.jpg",
  "SW 308": "/assets/hardware/vvp_sw_308.jpg",
  "SK-1": "/assets/hardware/vvp_sk_1.jpg",
  "SK-2": "/assets/hardware/vvp_sk_2.jpg",
  "SK-3": "/assets/hardware/vvp_sk_3.jpg",
  "SK-4": "/assets/hardware/vvp_sk_4.jpg",
  "SK-5": "/assets/hardware/vvp_sk_5.jpg",
  "SK-6": "/assets/hardware/vvp_sk_6.jpg",
  "SK-7": "/assets/hardware/vvp_sk_7.jpg",
  "SK-8": "/assets/hardware/vvp_sk_8.jpg",
  "SB 900": "/assets/hardware/vvp_sb_900.jpg",
  "SB 902": "/assets/hardware/vvp_sb_902.jpg",
  "SE 904": "/assets/hardware/vvp_se_904.jpg",
  "SBF 906": "/assets/hardware/vvp_sbf_906.jpg",
  "SBQ 800": "/assets/hardware/vvp_sbq_800.jpg",
  "SBQ 802": "/assets/hardware/vvp_sbq_802.jpg",
  "SBQ 804": "/assets/hardware/vvp_sbq_804.jpg",
  "SBQ 806": "/assets/hardware/vvp_sbq_806.jpg",
  "SF 430": "/assets/hardware/vvp_sf_430.jpg",
  "SF 431": "/assets/hardware/vvp_sf_431.jpg",
  "SF 439": "/assets/hardware/vvp_sf_439.jpg",
  "GC-501": "/assets/hardware/vvp_gc_501.jpg",
  "GC-502": "/assets/hardware/vvp_gc_502.jpg",
  "GC-503": "/assets/hardware/vvp_gc_503.jpg",
  "GC-504": "/assets/hardware/vvp_gc_504.jpg",
  "GC-505": "/assets/hardware/vvp_gc_505.jpg",
  "GC-506": "/assets/hardware/vvp_gc_506.jpg",
  "GC-507": "/assets/hardware/vvp_gc_507.jpg",
  "VVP-H600": "/assets/hardware/vvp_vvp_h600.jpg",
  "VVP-SEAL": "/assets/hardware/vvp_vvp_seal.jpg",
  "RP-302": "/assets/hardware/rp_rp_302.jpg",
  "RP-303": "/assets/hardware/rp_rp_303.jpg",
  "RP-304": "/assets/hardware/rp_rp_304.jpg",
  "RP-3041": "/assets/hardware/rp_rp_3041.jpg",
  "RP-3049": "/assets/hardware/rp_rp_3049.jpg",
  "BL-301": "/assets/hardware/rp_bl_301.jpg",
  "BL-302": "/assets/hardware/rp_bl_302.jpg",
  "BL-303": "/assets/hardware/rp_bl_303.jpg",
  "BL-304": "/assets/hardware/rp_bl_304.jpg",
  "BL-305": "/assets/hardware/rp_bl_305.jpg",
  "RP-303B": "/assets/hardware/rp_rp_303b.jpg",
  "RP-304B": "/assets/hardware/rp_rp_304b.jpg",
  "RP-3041B": "/assets/hardware/rp_rp_3041b.jpg",
  "RP-3049B": "/assets/hardware/rp_rp_3049b.jpg",
  "RP-303G": "/assets/hardware/rp_rp_303g.jpg",
  "RP-304G": "/assets/hardware/rp_rp_304g.jpg",
  "RP-3041G": "/assets/hardware/rp_rp_3041g.jpg",
  "RP-3049G": "/assets/hardware/rp_rp_3049g.jpg",
  "BL-101": "/assets/hardware/rp_bl_101.jpg",
  "BL-102": "/assets/hardware/rp_bl_102.jpg",
  "BL-103": "/assets/hardware/rp_bl_103.jpg",
  "BL-900": "/assets/hardware/rp_bl_900.jpg",
  "BL-902": "/assets/hardware/rp_bl_902.jpg",
  "BL-906": "/assets/hardware/rp_bl_906.jpg",
  "BL-101A": "/assets/hardware/rp_bl_101a.jpg",
  "BL-102A": "/assets/hardware/rp_bl_102a.jpg",
  "BL-107": "/assets/hardware/rp_bl_107.jpg",
  "BL-108": "/assets/hardware/rp_bl_108.jpg",
  "BL-109": "/assets/hardware/rp_bl_109.jpg",
  "BL-113": "/assets/hardware/rp_bl_113.jpg",
  "BL-118": "/assets/hardware/rp_bl_118.jpg",
  "BL-07": "/assets/hardware/rp_bl_07.jpg",
  "BL-01": "/assets/hardware/rp_bl_01.jpg",
  "BL-02": "/assets/hardware/rp_bl_02.jpg",
  "BL-03": "/assets/hardware/rp_bl_03.jpg",
  "BL-900B": "/assets/hardware/rp_bl_900b.jpg",
  "BL-900G": "/assets/hardware/rp_bl_900g.jpg",
  "BL-201": "/assets/hardware/rp_bl_201.jpg",
  "BL-202": "/assets/hardware/rp_bl_202.jpg",
  "BL-203": "/assets/hardware/rp_bl_203.jpg",
  "BL-205": "/assets/hardware/rp_bl_205.jpg",
  "BL-206": "/assets/hardware/rp_bl_206.jpg",
  "BL-207": "/assets/hardware/rp_bl_207.jpg",
  "BL-208": "/assets/hardware/rp_bl_208.jpg",
  "BL-209": "/assets/hardware/rp_bl_209.jpg",
  "BL-211": "/assets/hardware/rp_bl_211.jpg",
  "BL-213": "/assets/hardware/rp_bl_213.jpg",
  "BL-400": "/assets/hardware/rp_bl_400.jpg",
  "BL-401": "/assets/hardware/rp_bl_401.jpg",
  "BL-261": "/assets/hardware/rp_bl_261.jpg",
  "BL-262": "/assets/hardware/rp_bl_262.jpg",
  "BL-265": "/assets/hardware/rp_bl_265.jpg",
  "BL-430": "/assets/hardware/rp_bl_430.jpg",
  "BL-268": "/assets/hardware/rp_bl_268.jpg",
  "ST-07": "/assets/hardware/rp_st_07.jpg",
  "GL-180": "/assets/hardware/rp_gl_180.jpg",
  "GL-101": "/assets/hardware/rp_gl_101.jpg",
  "GL-103": "/assets/hardware/rp_gl_103.jpg",
  "SS-01": "/assets/hardware/rp_ss_01.jpg",
  "SS-04": "/assets/hardware/rp_ss_04.jpg",
  "SS-07": "/assets/hardware/rp_ss_07.jpg",
  "SS-50": "/assets/hardware/rp_ss_50.jpg",
  "SS-60": "/assets/hardware/rp_ss_60.jpg",
  "RPS-500": "/assets/hardware/rp_rps_500.jpg",
  "RPS-501": "/assets/hardware/rp_rps_501.jpg",
  "RPS-502": "/assets/hardware/rp_rps_502.jpg",
  "RPS-503": "/assets/hardware/rp_rps_503.jpg",
  "RPS-504": "/assets/hardware/rp_rps_504.jpg",
  "RPS-505": "/assets/hardware/rp_rps_505.jpg",
  "RPS-506": "/assets/hardware/rp_rps_506.jpg",
  "RPS-507": "/assets/hardware/rp_rps_507.jpg",
  "RPS-511": "/assets/hardware/rp_rps_511.jpg",
  "RPS-512": "/assets/hardware/rp_rps_512.jpg",
  "RPS-513": "/assets/hardware/rp_rps_513.jpg",
  "RPS-518": "/assets/hardware/rp_rps_518.jpg",
  "RPS-502B": "/assets/hardware/rp_rps_502b.jpg",
  "RPS-503G": "/assets/hardware/rp_rps_503g.jpg",
  "RPS-605B": "/assets/hardware/rp_rps_605b.jpg",
  "RPS-605G": "/assets/hardware/rp_rps_605g.jpg",
  "MKT-SL-RLR": "/assets/hardware/mkt_sl_rlr.jpg",
  "MKT-SL-LCK": "/assets/hardware/mkt_sl_lck.jpg",
  "MKT-SL-KEY": "/assets/hardware/mkt_sl_key.jpg",
  "MKT-SL-KEY2": "/assets/hardware/mkt_sl_key2.jpg",
  "MKT-SL-DMY": "/assets/hardware/mkt_sl_dmy.jpg",
  "MKT-SL-DMY0": "/assets/hardware/mkt_sl_dmy0.jpg",
  "MKT-SL-BMP": "/assets/hardware/mkt_sl_bmp.jpg",
  "MKT-SL-BMP-SQ": "/assets/hardware/mkt_sl_bmp_sq.jpg",
  "MKT-SL-ILK": "/assets/hardware/mkt_sl_ilk.jpg",
  "MKT-SW-CLS": "/assets/hardware/mkt_sw_cls.jpg",
  "MKT-SW-HDL": "/assets/hardware/mkt_sw_hdl.jpg",
  "MKT-SW-BLT": "/assets/hardware/mkt_sw_blt.jpg",
  "MKT-SW-LCK": "/assets/hardware/mkt_hg_lck.jpg",
  "MKT-HG-RLR": "/assets/hardware/mkt_hg_rlr.jpg",
  "MKT-HG-GID": "/assets/hardware/mkt_hg_gid.jpg",
  "MKT-HG-LCK": "/assets/hardware/mkt_hg_lck.jpg",
  "MKT-UN-HNG": "/assets/hardware/mkt_un_hng.jpg",
  "MKT-UN-HDL": "/assets/hardware/mkt_un_hdl_l.jpg",
  "MKT-UN-HDL-R": "/assets/hardware/mkt_un_hdl_r.jpg",
  "MKT-RUB-01": "/assets/hardware/mkt_rub_01.jpg",
  "MKT-RUB-02": "/assets/hardware/mkt_rub_02.jpg",
  "MKT-RUB-04": "/assets/hardware/mkt_rub_04.jpg",
  "MKT-RUB-05": "/assets/hardware/mkt_rub_05.jpg",
  "MKT-RUB-06": "/assets/hardware/mkt_rub_06.jpg",
  "MKT-RUB-07": "/assets/hardware/mkt_rub_07.jpg",
  "MKT-RUB-10": "/assets/hardware/mkt_rub_10.jpg"
};

const ALUPRO_HARDWARE_CODES: Record<string, string> = {
  "HD-929-2": "/assets/alupro/1be83179.jpg",
  "HD-929-4": "/assets/alupro/1be83179.jpg",
  "050-1520-2": "/assets/alupro/1be83179.jpg",
  "01-002": "/assets/alupro/cdc046ef.jpg",
  "01-003": "/assets/alupro/cdc046ef.jpg",
  "HD-640": "/assets/alupro/9ddf6d4d.jpg",
  "HD-640A": "/assets/alupro/9ddf6d4d.jpg",
  "HD-640B": "/assets/alupro/9ddf6d4d.jpg",
  "05-006": "/assets/alupro/57eb29b1.jpg",
  "05-007": "/assets/alupro/57eb29b1.jpg",
  "05-008": "/assets/alupro/9ddf6d4d.jpg",
  "05-009": "/assets/alupro/9ddf6d4d.jpg",
  "HD-643": "/assets/alupro/48de300e.jpg",
  "HD-643A": "/assets/alupro/48de300e.jpg",
  "HD-643B": "/assets/alupro/48de300e.jpg",
  "HD-642": "/assets/alupro/05a6a3f6.jpg",
  "05-004": "/assets/alupro/05a6a3f6.jpg",
  "HD-641": "/assets/alupro/adf52c7e.jpg",
  "HD-474": "/assets/alupro/2c4b8130.jpg",
  "HD-320": "/assets/alupro/120c52ff.jpg",
  "HD-312": "/assets/alupro/120c52ff.jpg",
  "HD-305": "/assets/alupro/120c52ff.jpg",
  "00-019": "/assets/alupro/120c52ff.jpg",
  "HD-622": "/assets/alupro/8571b905.jpg",
  "HD-626": "/assets/alupro/185ae7a2.jpg",
  "HD-453": "/assets/alupro/b8e27ded.jpg",
  "HD-481A": "/assets/alupro/3fa25e09.jpg",
  "00-024": "/assets/alupro/3fa25e09.jpg",
  "HD-414": "/assets/alupro/120c52ff.jpg",
  "HD-414D": "/assets/alupro/120c52ff.jpg",
  "HD-414-C2": "/assets/alupro/120c52ff.jpg",
  "HD-414-B": "/assets/alupro/120c52ff.jpg",
  "00-001": "/assets/alupro/3fa25e09.jpg",
  "00-030": "/assets/alupro/120c52ff.jpg",
  "00-031": "/assets/alupro/120c52ff.jpg",
  "HD-851": "/assets/alupro/62d17139.jpg",
  "HD-310": "/assets/alupro/acfb50ec.jpg",
  "HD-321": "/assets/alupro/acfb50ec.jpg",
  "HD-342": "/assets/alupro/62d17139.jpg",
  "HD-801": "/assets/alupro/78bb471c.jpg",
  "HD-1103": "/assets/alupro/a2dff7cd.jpg",
  "HD-1176A": "/assets/alupro/a2dff7cd.jpg",
  "HD-1176B": "/assets/alupro/a2dff7cd.jpg",
  "HD-1102": "/assets/alupro/ccee5a6a.jpg",
  "HD-1104": "/assets/alupro/1c985c62.jpg",
  "HD-1105": "/assets/alupro/1c985c62.jpg",
  "ICONIQ_LOCKING_PINS": "/assets/alupro/1c985c62.jpg",
  "HD-1100": "/assets/alupro/e079d11e.jpg",
  "HD-1101": "/assets/alupro/e079d11e.jpg",
  "HD-1115": "/assets/alupro/e079d11e.jpg",
  "HD-1126": "/assets/alupro/a528b55a.jpg",
  "HD-1129B": "/assets/alupro/70cf2d93.jpg",
  "HD-348C": "/assets/alupro/70cf2d93.jpg",
  "ICONIQ_U_RECEIVERS": "/assets/alupro/a528b55a.jpg",
  "B24010": "/assets/alupro/bcb3e414.jpg",
  "04-016": "/assets/alupro/bcb3e414.jpg",
  "04-025": "/assets/alupro/3869df86.jpg",
  "HD-214": "/assets/alupro/96d3fc97.jpg",
  "04-014": "/assets/alupro/96d3fc97.jpg",
  "HD-200": "/assets/alupro/e6682e73.jpg",
  "HD-200A": "/assets/alupro/e6682e73.jpg",
  "HD-1180": "/assets/alupro/e6682e73.jpg",
  "02-001": "/assets/alupro/e6682e73.jpg",
  "02-002": "/assets/alupro/e6682e73.jpg",
  "HD-1025A": "/assets/alupro/28f6d3f5.jpg",
  "HD-1021": "/assets/alupro/54034218.jpg",
  "HD-1022": "/assets/alupro/54034218.jpg",
  "HD-1030": "/assets/alupro/1d3b2535.jpg",
  "HD-1033B": "/assets/alupro/1d3b2535.jpg",
  "HD-1015": "/assets/alupro/b8784b6d.jpg",
  "HD-1035A": "/assets/alupro/b8784b6d.jpg",
  "02-037": "/assets/alupro/b8784b6d.jpg",
  "04-001": "/assets/alupro/3cdbf139.jpg",
  "04-011": "/assets/alupro/3cdbf139.jpg",
  "04-029": "/assets/alupro/3cdbf139.jpg",
  "HD-1250": "/assets/alupro/a283261c.jpg",
  "02-028": "/assets/alupro/a283261c.jpg",
  "02-036": "/assets/alupro/db5db97a.jpg",
  "02-021": "/assets/alupro/e2082b9c.jpg",
  "02-027": "/assets/alupro/4d026bd7.jpg",
  "02-030": "/assets/alupro/4d026bd7.jpg",
  "02-034": "/assets/alupro/4d026bd7.jpg",
  "02-015": "/assets/alupro/5f899ed0.jpg",
  "02-016": "/assets/alupro/5f899ed0.jpg",
  "02-025": "/assets/alupro/5f899ed0.jpg",
  "02-035": "/assets/alupro/5f899ed0.jpg",
  "MS-2000": "/assets/alupro/523d300c.jpg",
  "KL-MS 7016": "/assets/alupro/523d300c.jpg",
  "3DI": "/assets/alupro/1a364c38.jpg"
};

const ALUPRO_HARDWARE_KEYWORDS: ReadonlyArray<readonly [string, string]> = [
  [
    "ล้อรางแขวน",
    "/assets/alupro/c11263cf.jpg"
  ],
  [
    "ล้อตลับ",
    "/assets/alupro/1be83179.jpg"
  ],
  [
    "ลูกล้อตลับ",
    "/assets/alupro/1be83179.jpg"
  ],
  [
    "ล๊อตตัว",
    "/assets/alupro/1be83179.jpg"
  ],
  [
    "ล้อคู่สแตนเลส",
    "/assets/alupro/1be83179.jpg"
  ],
  [
    "ล้อบน",
    "/assets/alupro/9ddf6d4d.jpg"
  ],
  [
    "carrier",
    "/assets/alupro/9ddf6d4d.jpg"
  ],
  [
    "pivot",
    "/assets/alupro/57eb29b1.jpg"
  ],
  [
    "ไกด์ล่าง",
    "/assets/alupro/48de300e.jpg"
  ],
  [
    "ล้อบานเลื่อน",
    "/assets/alupro/cdc046ef.jpg"
  ],
  [
    "ลูกล้อ",
    "/assets/alupro/cdc046ef.jpg"
  ],
  [
    "บานพับมือจับ",
    "/assets/alupro/05a6a3f6.jpg"
  ],
  [
    "บานพับพร้อมมือจับ",
    "/assets/alupro/05a6a3f6.jpg"
  ],
  [
    "hinge handle",
    "/assets/alupro/05a6a3f6.jpg"
  ],
  [
    "บานพับปกติ",
    "/assets/alupro/adf52c7e.jpg"
  ],
  [
    "บานพับกลาง",
    "/assets/alupro/adf52c7e.jpg"
  ],
  [
    "บานพับกรอบบน",
    "/assets/alupro/9ddf6d4d.jpg"
  ],
  [
    "ปากเป็ด",
    "/assets/alupro/2c4b8130.jpg"
  ],
  [
    "มือจับตอนเลื่อนบาน",
    "/assets/alupro/2c4b8130.jpg"
  ],
  [
    "ปลายกลอน",
    "/assets/alupro/120c52ff.jpg"
  ],
  [
    "สลักตอนล่าง",
    "/assets/alupro/120c52ff.jpg"
  ],
  [
    "ตอนบานล่าง",
    "/assets/alupro/120c52ff.jpg"
  ],
  [
    "flush bolt",
    "/assets/alupro/120c52ff.jpg"
  ],
  [
    "4 bar",
    "/assets/alupro/8571b905.jpg"
  ],
  [
    "4bar",
    "/assets/alupro/8571b905.jpg"
  ],
  [
    "friction stay",
    "/assets/alupro/8571b905.jpg"
  ],
  [
    "บานพับกระทุ้งยูเนี่ยน",
    "/assets/alupro/6357ebab.jpg"
  ],
  [
    "บานพับกระทุ้ง",
    "/assets/alupro/8571b905.jpg"
  ],
  [
    "บานพับบานกระทุ้ง",
    "/assets/alupro/8571b905.jpg"
  ],
  [
    "บานพับซ่อน",
    "/assets/alupro/8571b905.jpg"
  ],
  [
    "บานพับแขนค้ำ",
    "/assets/alupro/8571b905.jpg"
  ],
  [
    "บานพับบานเปิด",
    "/assets/alupro/185ae7a2.jpg"
  ],
  [
    "บานพับประตู",
    "/assets/alupro/08dcf4df.jpg"
  ],
  [
    "บานพับ",
    "/assets/alupro/185ae7a2.jpg"
  ],
  [
    "โช๊คสวิง",
    "/assets/alupro/ffc37936.jpg"
  ],
  [
    "โช้คบานสวิง",
    "/assets/alupro/ffc37936.jpg"
  ],
  [
    "โช๊คบานสวิง",
    "/assets/alupro/ffc37936.jpg"
  ],
  [
    "ชุดกุญแจบานสวิง",
    "/assets/alupro/acfb50ec.jpg"
  ],
  [
    "มือจับบานสวิง",
    "/assets/hardware/vvp_vvp_h600.jpg"
  ],
  [
    "ไกด์ประคองล่าง",
    "/assets/alupro/48de300e.jpg"
  ],
  [
    "ตัวหนีบแขวนกระจก",
    "/assets/hardware/auto_clmp.jpg"
  ],
  [
    "ตัวประคองพื้นบานเลื่อนออโต้",
    "/assets/hardware/mkt_hg_gid.jpg"
  ],
  [
    "ตัวประคองพื้น",
    "/assets/hardware/mkt_hg_gid.jpg"
  ],
  [
    "มอเตอร์ประตูออโต้",
    "/assets/hardware/auto_op.jpg"
  ],
  [
    "เซนเซอร์เปิดประตู",
    "/assets/hardware/auto_sns.jpg"
  ],
  [
    "ใบเกล็ด",
    "/assets/profiles/alu_io_0208.png"
  ],
  [
    "มือจับกระทุ้งยูเนี่ยน",
    "/assets/alupro/7ff3e10b.jpg"
  ],
  [
    "มือจับกระทุ้ง",
    "/assets/alupro/3fa25e09.jpg"
  ],
  [
    "spindle",
    "/assets/alupro/3fa25e09.jpg"
  ],
  [
    "เขาควาย",
    "/assets/alupro/3fa25e09.jpg"
  ],
  [
    "mortise lock",
    "/assets/alupro/3fa25e09.jpg"
  ],
  [
    "มือจับบานพร้อมกุญแจ",
    "/assets/alupro/3fa25e09.jpg"
  ],
  [
    "auto lock",
    "/assets/alupro/120c52ff.jpg"
  ],
  [
    "multi point",
    "/assets/alupro/62d17139.jpg"
  ],
  [
    "multi-point",
    "/assets/alupro/62d17139.jpg"
  ],
  [
    "multi-lock",
    "/assets/alupro/62d17139.jpg"
  ],
  [
    "มัลติพอยท์",
    "/assets/alupro/62d17139.jpg"
  ],
  [
    "มัลติพ้อย",
    "/assets/alupro/62d17139.jpg"
  ],
  [
    "ยกล็อค",
    "/assets/alupro/62d17139.jpg"
  ],
  [
    "ปากนกแก้ว",
    "/assets/alupro/120c52ff.jpg"
  ],
  [
    "มือจับฝังล็อก+กุญแจ",
    "/assets/hardware/alu_akl_mtsl025.jpg"
  ],
  [
    "มือจับฝังบานแขวน",
    "/assets/hardware/alu_akl_mtsl025.jpg"
  ],
  [
    "มือจับฝังล็อก",
    "/assets/hardware/alu_akl_mtsl028.jpg"
  ],
  [
    "มือจับฝังดัมมี่",
    "/assets/hardware/alu_akl_mtsl028.jpg"
  ],
  [
    "มือจับฝัง",
    "/assets/hardware/alu_akl_mtsl028.jpg"
  ],
  [
    "มือจับดัมมี่",
    "/assets/alupro/3fa25e09.jpg"
  ],
  [
    "dummy",
    "/assets/alupro/3fa25e09.jpg"
  ],
  [
    "มือจับ",
    "/assets/alupro/3fa25e09.jpg"
  ],
  [
    "ไส้กุญแจ",
    "/assets/alupro/78bb471c.jpg"
  ],
  [
    "เสื้อกุญแจ",
    "/assets/alupro/62d17139.jpg"
  ],
  [
    "cdq",
    "/assets/alupro/acfb50ec.jpg"
  ],
  [
    "ตลับกุญแจ",
    "/assets/alupro/acfb50ec.jpg"
  ],
  [
    "ตลับกลอน",
    "/assets/alupro/acfb50ec.jpg"
  ],
  [
    "ชุดล็อก",
    "/assets/alupro/62d17139.jpg"
  ],
  [
    "แกนเกียร์",
    "/assets/alupro/a2dff7cd.jpg"
  ],
  [
    "t-gear",
    "/assets/alupro/a2dff7cd.jpg"
  ],
  [
    "connection rod",
    "/assets/alupro/a2dff7cd.jpg"
  ],
  [
    "ขาล็อกตัว t",
    "/assets/alupro/a2dff7cd.jpg"
  ],
  [
    "กระดุม",
    "/assets/alupro/ccee5a6a.jpg"
  ],
  [
    "ปุ่มล็อค",
    "/assets/alupro/1c985c62.jpg"
  ],
  [
    "ปุ่มล็อก",
    "/assets/alupro/1c985c62.jpg"
  ],
  [
    "ปุ่มเสริม",
    "/assets/alupro/1c985c62.jpg"
  ],
  [
    "หมุดล็อค",
    "/assets/alupro/ccee5a6a.jpg"
  ],
  [
    "ขอมัลติพอยท์",
    "/assets/alupro/1c985c62.jpg"
  ],
  [
    "แป้นรับล็อก",
    "/assets/alupro/a528b55a.jpg"
  ],
  [
    "แป้นรับล็อค",
    "/assets/alupro/a528b55a.jpg"
  ],
  [
    "ยูรับล็อค",
    "/assets/alupro/70cf2d93.jpg"
  ],
  [
    "ยูรับล็อก",
    "/assets/alupro/70cf2d93.jpg"
  ],
  [
    "u lock",
    "/assets/alupro/70cf2d93.jpg"
  ],
  [
    "จุดรับล็อค",
    "/assets/alupro/e079d11e.jpg"
  ],
  [
    "ตัวรับล็อก",
    "/assets/alupro/e079d11e.jpg"
  ],
  [
    "รับล็อก",
    "/assets/alupro/e079d11e.jpg"
  ],
  [
    "striker",
    "/assets/alupro/3869df86.jpg"
  ],
  [
    "receiver",
    "/assets/alupro/bcb3e414.jpg"
  ],
  [
    "สปิก๊อต",
    "/assets/alupro/96d3fc97.jpg"
  ],
  [
    "sprigot",
    "/assets/alupro/96d3fc97.jpg"
  ],
  [
    "ฉากปรับมุม",
    "/assets/alupro/96d3fc97.jpg"
  ],
  [
    "ฉากเข้ามุม",
    "/assets/alupro/96d3fc97.jpg"
  ],
  [
    "ข้อต่อเข้ามุม",
    "/assets/alupro/96d3fc97.jpg"
  ],
  [
    "ล็อคมุม",
    "/assets/alupro/96d3fc97.jpg"
  ],
  [
    "มุมมุ้งลวด",
    "/assets/alupro/96d3fc97.jpg"
  ],
  [
    "ฉากประคอง",
    "/assets/alupro/e6682e73.jpg"
  ],
  [
    "ฉากประกอบ",
    "/assets/alupro/e6682e73.jpg"
  ],
  [
    "ฉากข้อต่อ",
    "/assets/alupro/3c052cea.jpg"
  ],
  [
    "แผ่นประกับ",
    "/assets/alupro/e6682e73.jpg"
  ],
  [
    "แผ่นอะลูมิเนียมปิด",
    "/assets/alupro/e6682e73.jpg"
  ],
  [
    "hd-1025",
    "/assets/alupro/28f6d3f5.jpg"
  ],
  [
    "ตะแกรง",
    "/assets/alupro/28f6d3f5.jpg"
  ],
  [
    "ฝาปิดน้ำเข้า",
    "/assets/alupro/d7eb0689.jpg"
  ],
  [
    "ฝาปิดน้ำออก",
    "/assets/alupro/54034218.jpg"
  ],
  [
    "ฝาปิดรูน้ำ",
    "/assets/alupro/54034218.jpg"
  ],
  [
    "ฝาปิดระบายน้ำ",
    "/assets/alupro/54034218.jpg"
  ],
  [
    "ฝาปิดตบ",
    "/assets/alupro/1d3b2535.jpg"
  ],
  [
    "ฝาปิดเสา",
    "/assets/alupro/1d3b2535.jpg"
  ],
  [
    "ยางกันกระแทกแบบกลม",
    "/assets/alupro/deae6e29.jpg"
  ],
  [
    "ยางกันกระแทก",
    "/assets/alupro/b8784b6d.jpg"
  ],
  [
    "ยางกันชน",
    "/assets/alupro/b8784b6d.jpg"
  ],
  [
    "ยางกันลม",
    "/assets/alupro/b8784b6d.jpg"
  ],
  [
    "ยางกันน้ำ",
    "/assets/alupro/b8784b6d.jpg"
  ],
  [
    "setting block",
    "/assets/alupro/b8784b6d.jpg"
  ],
  [
    "กันบานตก",
    "/assets/alupro/3cdbf139.jpg"
  ],
  [
    "ปรับบานกันตก",
    "/assets/alupro/3cdbf139.jpg"
  ],
  [
    "ตัวหยุดบาน",
    "/assets/alupro/3cdbf139.jpg"
  ],
  [
    "ตัวล็อคเสริม",
    "/assets/alupro/3cdbf139.jpg"
  ],
  [
    "ยางอุดรู",
    "/assets/alupro/3cb6cbc1.jpg"
  ],
  [
    "ยางปิดรู",
    "/assets/alupro/3cb6cbc1.jpg"
  ],
  [
    "สักหลาด",
    "/assets/alupro/a283261c.jpg"
  ],
  [
    "mohair",
    "/assets/alupro/a283261c.jpg"
  ],
  [
    "ยางกระจก",
    "/assets/alupro/e2082b9c.jpg"
  ],
  [
    "ยางหุ้ม",
    "/assets/alupro/e2082b9c.jpg"
  ],
  [
    "ยางอุดมุ้ง",
    "/assets/alupro/4d026bd7.jpg"
  ],
  [
    "ยางอัด",
    "/assets/alupro/4d026bd7.jpg"
  ],
  [
    "wedge",
    "/assets/alupro/4d026bd7.jpg"
  ],
  [
    "seal",
    "/assets/alupro/5f899ed0.jpg"
  ],
  [
    "tpe",
    "/assets/alupro/5f899ed0.jpg"
  ],
  [
    "สกรู",
    "/assets/alupro/9ec2d256.jpg"
  ],
  [
    "screw",
    "/assets/alupro/9ec2d256.jpg"
  ],
  [
    "รีเวท",
    "/assets/alupro/c630bba4.jpg"
  ],
  [
    "acrylic",
    "/assets/alupro/1a364c38.jpg"
  ],
  [
    "ซิลิโคน",
    "/assets/hardware/gen_sil_01.jpg"
  ],
  [
    "sealant",
    "/assets/alupro/523d300c.jpg"
  ],
  [
    "pu",
    "/assets/alupro/523d300c.jpg"
  ]
];

const CUSTOM_PROFILE_OVERRIDES: Record<string, string> = {
  "2005": "/assets/profiles/nex_2005.png",
  "2006": "/assets/profiles/nex_2006.png",
  "4011": "/assets/profiles/nex_4011.png",
  "4012": "/assets/profiles/nex_4012.png",
  "4016": "/assets/profiles/nex_4016.png",
  "4017": "/assets/profiles/nex_4017.png",
  "SS-X219": "/assets/profiles/ss_x219.png",
  "SS-X206": "/assets/profiles/nex_ss_x206.png",
  "PS-0106": "/assets/profiles/nex_ps_0106.png",
  "PS-0107": "/assets/profiles/nex_ps_0107.png",
  "PS-0108": "/assets/profiles/nex_ps_0108.png",
  "PS-0109": "/assets/profiles/nex_ps_0109.png",
  "PS-0110": "/assets/profiles/nex_ps_0110.png",
  "PS-0111": "/assets/profiles/nex_ps_0111.png",
  "PS-0112": "/assets/profiles/nex_ps_0112.png",
  "PS-0113": "/assets/profiles/nex_ps_0113.png",
  "PS-0114": "/assets/profiles/nex_ps_0114.png",
  "PS-0206": "/assets/profiles/nex_ps_0206.png",
  "PS-0207": "/assets/profiles/nex_ps_0207.png",
  "PS-0208": "/assets/profiles/nex_ps_0208.png",
  "PS-0209": "/assets/profiles/nex_ps_0209.png",
  "PS-0210": "/assets/profiles/nex_ps_0210.png",
  "PC-0104": "/assets/profiles/nex_pc_0104.png",
  "PC-0105": "/assets/profiles/nex_pc_0105.png",
  "PC-0106": "/assets/profiles/nex_pc_0106.png",
  "PC-0107": "/assets/profiles/nex_pc_0107.png",
  "PC-0203": "/assets/profiles/nex_pc_0203.png",
  "PC-0204": "/assets/profiles/nex_pc_0204.png",
  "PC-0205": "/assets/profiles/nex_pc_0205.png",
  "PF-0101": "/assets/profiles/nex_pf_0101.png",
  "PF-0102": "/assets/profiles/nex_pf_0102.png",
  "PF-0103": "/assets/profiles/nex_pf_0103.png",
  "A30274": "/assets/profiles/nex_a30274.png",
  "A10261": "/assets/profiles/nex_a10261.png",
  "030065": "/assets/profiles/nex_030065.png",
  "010129": "/assets/profiles/nex_010129.png",
  "010009": "/assets/profiles/nex_010009.png",
  "010010": "/assets/profiles/nex_010010.png"
};

const ALUPRO_PROFILE_IMAGES: Record<string, string> = {
  "259": "/assets/profiles/alu_mkt_259.png",
  "434": "/assets/profiles/alu_434.png",
  "2001": "/assets/profiles/alu_mkt_2001.png",
  "2003": "/assets/profiles/alu_mkt_2003.png",
  "2044": "/assets/profiles/alu_2044.png",
  "3001": "/assets/profiles/alu_mkt_3001.png",
  "3002": "/assets/profiles/alu_mkt_3002.png",
  "3003": "/assets/profiles/alu_mkt_3003.png",
  "3004": "/assets/profiles/alu_mkt_3004.png",
  "3005": "/assets/profiles/alu_mkt_3005.png",
  "3006": "/assets/profiles/alu_mkt_3006.png",
  "3012": "/assets/profiles/alu_mkt_3012.png",
  "3013": "/assets/profiles/alu_mkt_3013.png",
  "3014": "/assets/profiles/alu_mkt_3014.png",
  "3015": "/assets/profiles/alu_mkt_3015.png",
  "3016": "/assets/profiles/alu_mkt_3016.png",
  "3017": "/assets/profiles/alu_mkt_3017.png",
  "3018": "/assets/profiles/alu_mkt_3018.png",
  "3019": "/assets/profiles/alu_mkt_3019.png",
  "3020": "/assets/profiles/alu_mkt_3020.png",
  "3026": "/assets/profiles/alu_mkt_3026.png",
  "3027": "/assets/profiles/alu_mkt_3027.png",
  "3030": "/assets/profiles/alu_mkt_3030.png",
  "3031": "/assets/profiles/alu_mkt_3031.png",
  "3032": "/assets/profiles/alu_mkt_3032.png",
  "3047": "/assets/profiles/alu_mkt_3047.png",
  "3058": "/assets/profiles/alu_mkt_3058.png",
  "3060": "/assets/profiles/alu_mkt_3060.png",
  "3061": "/assets/profiles/alu_mkt_3061.png",
  "3062": "/assets/profiles/alu_mkt_3062.png",
  "3063": "/assets/profiles/alu_mkt_3063.png",
  "3064": "/assets/profiles/alu_mkt_3064.png",
  "3067": "/assets/profiles/alu_mkt_3067.png",
  "3092": "/assets/profiles/alu_mkt_3092.png",
  "3093": "/assets/profiles/alu_mkt_3093.png",
  "3094": "/assets/profiles/alu_mkt_3094.png",
  "3095": "/assets/profiles/alu_mkt_3095.png",
  "3096": "/assets/profiles/alu_mkt_3096.png",
  "3097": "/assets/profiles/alu_mkt_3097.png",
  "3116": "/assets/profiles/alu_mkt_3116.png",
  "3174": "/assets/profiles/alu_mkt_3174.png",
  "3185": "/assets/profiles/alu_mkt_3185.png",
  "3325": "/assets/profiles/alu_mkt_3325.png",
  "3344": "/assets/profiles/alu_mkt_3344.png",
  "3545": "/assets/profiles/alu_mkt_3545.png",
  "3546": "/assets/profiles/alu_mkt_3546.png",
  "4001": "/assets/profiles/alu_mkt_4001.png",
  "4002": "/assets/profiles/alu_mkt_4002.png",
  "4003": "/assets/profiles/alu_mkt_4003.png",
  "4004": "/assets/profiles/alu_mkt_4004.png",
  "4005": "/assets/profiles/alu_mkt_4005.png",
  "4006": "/assets/profiles/alu_mkt_4006.png",
  "4010": "/assets/profiles/alu_mkt_4010.png",
  "4013": "/assets/profiles/alu_mkt_4013.png",
  "4014": "/assets/profiles/alu_mkt_4014.png",
  "4015": "/assets/profiles/alu_mkt_4015.png",
  "4018": "/assets/profiles/alu_mkt_4018.png",
  "4024": "/assets/profiles/alu_mkt_4024.png",
  "4112": "/assets/profiles/alu_mkt_4112.png",
  "4394": "/assets/profiles/alu_mkt_4394.png",
  "4484": "/assets/profiles/alu_mkt_4484.png",
  "4799": "/assets/profiles/alu_mkt_4799.png",
  "4800": "/assets/profiles/alu_mkt_4800.png",
  "4869": "/assets/profiles/alu_mkt_4869.png",
  "4870": "/assets/profiles/alu_mkt_4870.png",
  "4871": "/assets/profiles/alu_mkt_4871.png",
  "4872": "/assets/profiles/alu_mkt_4872.png",
  "5005": "/assets/profiles/alu_mkt_5005.png",
  "5008": "/assets/profiles/alu_mkt_5008.png",
  "5009": "/assets/profiles/alu_mkt_5009.png",
  "5025": "/assets/profiles/alu_mkt_5025.png",
  "5076": "/assets/profiles/alu_mkt_5076.png",
  "5080": "/assets/profiles/alu_mkt_5080.png",
  "5499": "/assets/profiles/alu_mkt_5499.png",
  "9295": "/assets/profiles/alu_mkt_9295.png",
  "9296": "/assets/profiles/alu_mkt_9296.png",
  "13001": "/assets/profiles/alu_mkt_13001.png",
  "14003": "/assets/profiles/alu_mkt_14003.png",
  "14004": "/assets/profiles/alu_mkt_14004.png",
  "14005": "/assets/profiles/alu_mkt_14005.png",
  "14007": "/assets/profiles/alu_mkt_14007.png",
  "14008": "/assets/profiles/alu_mkt_14008.png",
  "14009": "/assets/profiles/alu_mkt_14009.png",
  "14010": "/assets/profiles/alu_mkt_14010.png",
  "15100": "/assets/alupro/97c0b71d.jpg",
  "15101": "/assets/alupro/7300ca95.jpg",
  "15104": "/assets/alupro/8505ef5c.jpg",
  "15105": "/assets/alupro/2c7f0014.jpg",
  "15106": "/assets/alupro/8c45ee5f.jpg",
  "15109": "/assets/alupro/9889fac0.jpg",
  "15110": "/assets/alupro/df29f6cd.jpg",
  "15112": "/assets/alupro/2f350747.jpg",
  "15113": "/assets/alupro/b226e534.jpg",
  "15115": "/assets/alupro/a4362899.jpg",
  "15116": "/assets/alupro/a9ecf803.jpg",
  "15121": "/assets/alupro/e55d9f10.jpg",
  "15123": "/assets/alupro/f29b54fd.jpg",
  "15125": "/assets/alupro/d2cb3a26.jpg",
  "15126": "/assets/alupro/0510dc75.jpg",
  "15135": "/assets/alupro/9343d9b8.jpg",
  "15146": "/assets/alupro/6db307c3.jpg",
  "15149": "/assets/alupro/c24a9c8d.jpg",
  "15150": "/assets/alupro/80e30949.jpg",
  "15151": "/assets/alupro/ddcc64c6.jpg",
  "15156": "/assets/alupro/534217f7.jpg",
  "15157": "/assets/alupro/11e8d959.jpg",
  "15158": "/assets/alupro/f1248b70.jpg",
  "15167": "/assets/alupro/74bdc4bc.jpg",
  "15168": "/assets/alupro/0432ce65.jpg",
  "15169": "/assets/alupro/d8833d5c.jpg",
  "15171": "/assets/alupro/fc51c5cb.jpg",
  "15173": "/assets/alupro/f28f221b.jpg",
  "15174": "/assets/alupro/69aafbc1.jpg",
  "15196": "/assets/alupro/e874a7b3.jpg",
  "15668": "/assets/alupro/999a058e.jpg",
  "15675": "/assets/alupro/35996529.jpg",
  "15676": "/assets/alupro/2c65a3d2.jpg",
  "15678": "/assets/alupro/344974c5.jpg",
  "15888": "/assets/profiles/aluframe_15888.png",
  "15889": "/assets/profiles/aluframe_15889.png",
  "15890": "/assets/profiles/aluframe_15890.png",
  "15891": "/assets/profiles/aluframe_15891r.png",
  "15892": "/assets/profiles/aluframe_15892.png",
  "15893": "/assets/profiles/aluframe_15893.png",
  "15894": "/assets/profiles/aluframe_15894.png",
  "15895": "/assets/profiles/aluframe_15895.png",
  "15905": "/assets/alupro/5118d06e.jpg",
  "16029": "/assets/profiles/aluframe_16029.png",
  "16434": "/assets/profiles/aluframe_16434.png",
  "16435": "/assets/profiles/aluframe_16435.png",
  "16436": "/assets/profiles/aluframe_16436.png",
  "16447": "/assets/profiles/aluframe_16447r.png",
  "16448": "/assets/profiles/aluframe_16448r.png",
  "16449": "/assets/profiles/aluframe_16449.png",
  "16450": "/assets/profiles/aluframe_16450.png",
  "16451": "/assets/profiles/aluframe_16451r.png",
  "16452": "/assets/profiles/aluframe_16452r.png",
  "16453": "/assets/profiles/aluframe_16453r.png",
  "16457": "/assets/profiles/aluframe_16457r.png",
  "16458": "/assets/profiles/aluframe_16458.png",
  "16459": "/assets/profiles/aluframe_16459.png",
  "16460": "/assets/profiles/aluframe_16460.png",
  "27490": "/assets/alupro/b089047b.jpg",
  "42029": "/assets/alupro/e6299202.jpg",
  "310004": "/assets/profiles/alu_310004.png",
  "801-03": "/assets/alupro/809d85d0.jpg",
  "801-04": "/assets/alupro/b1fdd5d1.jpg",
  "801-02": "/assets/alupro/51f67a71.jpg",
  "801-06": "/assets/alupro/8bc440e6.jpg",
  "801-09": "/assets/alupro/f7e8daf3.jpg",
  "801-08": "/assets/alupro/db7d7740.jpg",
  "801-24": "/assets/alupro/426ae64d.jpg",
  "801-07": "/assets/alupro/d7eda83e.jpg",
  "801-10": "/assets/alupro/42281481.jpg",
  "802-17": "/assets/alupro/f70b7791.jpg",
  "802-13": "/assets/alupro/a1f9d978.jpg",
  "802-12": "/assets/alupro/f3d7499b.jpg",
  "810-06": "/assets/alupro/9ace630c.jpg",
  "811-03": "/assets/alupro/40f8c19c.jpg",
  "811-01": "/assets/alupro/923d6928.jpg",
  "804-15": "/assets/alupro/2b5e8698.jpg",
  "804-03": "/assets/alupro/ccc2d17a.jpg",
  "811-09": "/assets/alupro/9df04014.jpg",
  "804-18": "/assets/alupro/9b1accc1.jpg",
  "804-16": "/assets/alupro/b1585ca3.jpg",
  "811-07": "/assets/alupro/a1c8b901.jpg",
  "804-12": "/assets/alupro/7beeadf5.jpg",
  "807-05": "/assets/alupro/f67d61f3.jpg",
  "807-01": "/assets/alupro/e5c54c5d.jpg",
  "807-02": "/assets/alupro/63ed18f2.jpg",
  "803-01": "/assets/alupro/494c4785.jpg",
  "803-09": "/assets/alupro/19f42d81.jpg",
  "803-04": "/assets/alupro/6be7223a.jpg",
  "803-11": "/assets/alupro/7f6e8434.jpg",
  "803-02": "/assets/alupro/b069cbac.jpg",
  "812-06": "/assets/alupro/7cbec794.jpg",
  "812-07": "/assets/alupro/5d7ff678.jpg",
  "812-10": "/assets/alupro/60f41ccb.jpg",
  "802-06": "/assets/alupro/5cb798dd.jpg",
  "805-01": "/assets/alupro/db6f131f.jpg",
  "805-03": "/assets/alupro/94b78c45.jpg",
  "805-02": "/assets/alupro/7537f9ff.jpg",
  "805-04": "/assets/alupro/7fca1b97.jpg",
  "805-05": "/assets/alupro/93e9efc4.jpg",
  "805-06": "/assets/alupro/25a63e03.jpg",
  "B20001": "/assets/alupro/e7b129c6.jpg",
  "B20002": "/assets/alupro/27b8c312.jpg",
  "B20003": "/assets/alupro/3ced6b7e.jpg",
  "B20005": "/assets/alupro/55f80c40.jpg",
  "B20006": "/assets/alupro/65241ea9.jpg",
  "B20007": "/assets/alupro/b5aa1807.jpg",
  "B20009": "/assets/alupro/3fd41948.jpg",
  "B20024": "/assets/alupro/8a5256f0.jpg",
  "B20017": "/assets/alupro/75023fa0.jpg",
  "B20012": "/assets/alupro/47603309.jpg",
  "B20018": "/assets/alupro/7345e974.jpg",
  "B20019": "/assets/alupro/f5c385d5.jpg",
  "B25001": "/assets/alupro/81f41889.jpg",
  "B25002": "/assets/alupro/a44a6efa.jpg",
  "B25004": "/assets/alupro/f82632bf.jpg",
  "B24007": "/assets/alupro/99039356.jpg",
  "B24008": "/assets/alupro/399fffcf.jpg",
  "B25003": "/assets/alupro/70f4305d.jpg",
  "B26001": "/assets/alupro/b3e11316.jpg",
  "B26004": "/assets/alupro/2609ecde.jpg",
  "B26007": "/assets/alupro/86bddf25.jpg",
  "B24001": "/assets/alupro/8dbead19.jpg",
  "B24003": "/assets/alupro/eb55da67.jpg",
  "B24005": "/assets/alupro/a7529b73.jpg",
  "B24002": "/assets/alupro/ff937a08.jpg",
  "B24004": "/assets/alupro/b9485b18.jpg",
  "B24006": "/assets/alupro/737c6516.jpg",
  "B24009": "/assets/alupro/b88d5823.jpg",
  "SS-X103": "/assets/alupro/0ca0c2f7.jpg",
  "SS-0120": "/assets/alupro/c270ebc2.jpg",
  "SS-X102": "/assets/alupro/463e473d.jpg",
  "SS-X201": "/assets/alupro/ded15733.jpg",
  "SS-0139": "/assets/alupro/5aca9cf2.jpg",
  "SS-X203": "/assets/alupro/c8eed1e0.jpg",
  "SS-0117": "/assets/alupro/16b468b2.jpg",
  "SS-X204": "/assets/alupro/373eac56.jpg",
  "SS-0145": "/assets/alupro/6e502055.jpg",
  "030038": "/assets/alupro/66e7a7c8.jpg",
  "SS-0129": "/assets/alupro/109236c3.jpg",
  "SS-0138": "/assets/alupro/a6b5c2b2.jpg",
  "SS-0105": "/assets/alupro/7ffd1566.jpg",
  "SC-X101": "/assets/alupro/f14db19f.jpg",
  "SC-X102": "/assets/alupro/2b04e9c6.jpg",
  "SC-X105": "/assets/alupro/a1220bab.jpg",
  "SC-X201": "/assets/alupro/2df967cb.jpg",
  "SF-0102": "/assets/alupro/3fd1cdb5.jpg",
  "IO-0207": "/assets/alupro/1793aef7.jpg",
  "IO-0101": "/assets/alupro/a0c1bce1.jpg",
  "IO-0201": "/assets/alupro/aef67579.jpg",
  "IO-0203": "/assets/alupro/fd7c8b2c.jpg",
  "IS-0102": "/assets/alupro/30b11915.jpg",
  "IS-0101": "/assets/alupro/53aaea59.jpg",
  "IS-0206": "/assets/alupro/1dcc50a7.jpg",
  "IS-0103": "/assets/alupro/2bfac9ee.jpg",
  "SS-X206": "/assets/alupro/8fad46e7.jpg",
  "IS-0104": "/assets/alupro/5d3d318d.jpg",
  "IS-0114": "/assets/alupro/b9e20991.jpg",
  "IS-0105": "/assets/alupro/f1d43868.jpg",
  "IS-0106": "/assets/alupro/9a6bcde6.jpg",
  "IS-0107": "/assets/alupro/19881cc0.jpg",
  "IS-0207": "/assets/alupro/33cb3589.jpg",
  "IS-0209": "/assets/alupro/1479a77e.jpg",
  "SLI-30625": "/assets/alupro/0e103c0b.jpg",
  "SLI-30911": "/assets/alupro/149d1b26.jpg",
  "SLI-33095": "/assets/alupro/77ba44b6.jpg",
  "SLI-30633": "/assets/alupro/2fd5b1db.jpg",
  "SLI-30627": "/assets/alupro/65fd6558.jpg",
  "SLI-30628": "/assets/alupro/93679faf.jpg",
  "SLI-30871": "/assets/alupro/d688d976.jpg",
  "F7979": "/assets/alupro/ac47deb6.jpg",
  "F7977": "/assets/alupro/63349105.jpg",
  "F7993": "/assets/alupro/33988e70.jpg",
  "F7986": "/assets/alupro/2d4ba39f.jpg",
  "F7988": "/assets/alupro/91cda54b.jpg",
  "F7994": "/assets/alupro/cb0bceea.jpg",
  "F7981": "/assets/alupro/b94c37b2.jpg",
  "F7982": "/assets/alupro/8ed8c3fe.jpg",
  "F7919": "/assets/alupro/9afad7a0.jpg",
  "F7978": "/assets/alupro/413a82b1.jpg",
  "F7976": "/assets/alupro/844948b1.jpg",
  "F7939": "/assets/alupro/fbb12d6c.jpg",
  "F7943": "/assets/alupro/f9d4fbc6.jpg",
  "F7935": "/assets/alupro/82969d36.jpg",
  "F7948": "/assets/alupro/69d62863.jpg",
  "F7859": "/assets/alupro/7bd74382.jpg",
  "F7938": "/assets/alupro/66eaa7d1.jpg",
  "F7960": "/assets/alupro/8cf29bbc.jpg",
  "F7864": "/assets/alupro/701acd13.jpg",
  "F7970": "/assets/alupro/c9dae244.jpg",
  "F7968": "/assets/alupro/940ca2e5.jpg",
  "F7969": "/assets/alupro/1d961b64.jpg",
  "F7971": "/assets/alupro/e820173b.jpg",
  "F7973": "/assets/alupro/e3a53b62.jpg",
  "F7972": "/assets/alupro/48813ec2.jpg",
  "F7975": "/assets/alupro/6542e872.jpg",
  "SS-X219": "/assets/profiles/ss_x219.png",
  "เฟรมบนไม่ติดกล่อง": "/assets/alupro/ce723f4b.jpg",
  "เฟรมล่างไม่ติดกล่อง": "/assets/alupro/fdc611ed.jpg",
  "เฟรมข้างไม่ติดกล่อง": "/assets/alupro/322020dc.jpg",
  "เฟรมบนติดกล่อง": "/assets/alupro/200a1410.jpg",
  "เฟรมล่างติดกล่อง": "/assets/alupro/5b29947c.jpg",
  "เฟรมข้างติดกล่อง": "/assets/alupro/e7e43ce3.jpg",
  "เสากุญแจ": "/assets/alupro/685151f2.jpg",
  "เสากุญแจบานเลื่อน (เสาตั้ง)": "/assets/alupro/685151f2.jpg",
  "เสาเกี่ยว": "/assets/alupro/1f65d563.jpg",
  "เสาตาย": "/assets/alupro/74fbffe6.jpg",
  "กรอบบานขวางบน": "/assets/alupro/bd4877e5.jpg",
  "ขวางบน / ขวางล่าง": "/assets/alupro/bd4877e5.jpg",
  "กรอบบานขวางล่าง": "/assets/alupro/20474a68.jpg",
  "ฉากข้อต่อ": "/assets/alupro/3c052cea.jpg",
  "กล่องเรียบ": "/assets/profiles/alu_mkt_3013.png",
  "กล่องเรียบแนวตั้ง": "/assets/profiles/alu_mkt_3013.png",
  "กล่องเรียบแนวขวางล่าง": "/assets/profiles/alu_mkt_3013.png",
  "กล่องเรียบแนวขวางบน": "/assets/profiles/alu_mkt_3013.png",
  "เสาวงกบ (กล่องเรียบ)": "/assets/profiles/alu_mkt_3013.png",
  "เสาวงกบ (กล่องกุญแจ/กล่องเรียบ)": "/assets/profiles/alu_mkt_3013.png",
  "ขวางวงกบบน": "/assets/profiles/alu_mkt_3013.png",
  "ธรณีสวิง (วงกบล่าง)": "/assets/profiles/alu_mkt_3067.png",
  "กล่องแบ็คสั้น (วงกบบน)": "/assets/alupro/c7bbe247.jpg",
  "ฝาแบ็คสั้น": "/assets/alupro/13d7f8b6.jpg",
  "เสากุญแจบานสวิง (เสาตั้ง)": "/assets/alupro/caf718b1.jpg",
  "เสาบานสวิง (เสาตั้ง)": "/assets/alupro/caf718b1.jpg",
  "ขวางบนบานสวิง": "/assets/alupro/dd60aea4.jpg",
  "ขวางล่างบานสวิง": "/assets/alupro/7c70853b.jpg",
  "คิ้วสวิง": "/assets/alupro/bbbc793a.jpg",
  "กล่อง 1.6 นิ้ว ตั้ง / เสาข้างวงกบ": "/assets/alupro/bb6f3c77.jpg",
  "กล่อง 1.6 นิ้ว นอน / วงกบบน": "/assets/alupro/bb6f3c77.jpg",
  "รางแขวนบน (รางแขวนใหญ่)": "/assets/alupro/1d9819d2.jpg",
  "รางแขวนบน (กล่องรางแขวน)": "/assets/profiles/alu_mkt_3060.png",
  "กรอบนอกยูเนี่ยน": "/assets/alupro/2cfa5183.jpg",
  "กรอบในยูเนี่ยน": "/assets/alupro/2fe28be0.jpg",
  "คิ้วยูเนี่ยน": "/assets/alupro/68b6b5fd.jpg",
  "MS-FIBER-F": "/assets/profiles/nex_2006.png",
  "MS-FIBER-B": "/assets/profiles/nex_2005.png",
  "MS-SEC-F": "/assets/profiles/nex_4011.png",
  "MS-SEC-C": "/assets/profiles/nex_4012.png",
  "A30274": "/assets/profiles/alu_a30274.png",
  "AG659": "/assets/profiles/alu_ag659.png",
  "IC-0101": "/assets/profiles/alu_ic_0101.png",
  "IC-0102": "/assets/profiles/alu_ic_0102.png",
  "IC-0103": "/assets/profiles/alu_ic_0103.png",
  "IC-0105": "/assets/profiles/alu_ic_0105.png",
  "IC-0106": "/assets/profiles/alu_ic_0106.png",
  "IC-0107": "/assets/profiles/alu_ic_0107.png",
  "IC-0108": "/assets/profiles/alu_ic_0108.png",
  "IC-0109": "/assets/profiles/alu_ic_0109.png",
  "IC-0110": "/assets/profiles/alu_ic_0110.png",
  "IC-0201": "/assets/profiles/alu_ic_0201.png",
  "IC-0202": "/assets/profiles/alu_ic_0202.png",
  "IF-0101": "/assets/profiles/alu_if_0101.png",
  "IF-0102": "/assets/profiles/alu_if_0102.png",
  "IF-0103": "/assets/profiles/alu_if_0103.png",
  "IF-0104": "/assets/profiles/alu_if_0104.png",
  "IO-0102": "/assets/profiles/alu_io_0102.png",
  "IO-0202": "/assets/profiles/alu_io_0202.png",
  "IO-0204": "/assets/profiles/alu_io_0204.png",
  "IO-0205": "/assets/profiles/alu_io_0205.png",
  "IO-0206": "/assets/profiles/alu_io_0206.png",
  "IO-0208": "/assets/profiles/alu_io_0208.png",
  "IO-0209": "/assets/profiles/alu_io_0209.png",
  "IO-0210": "/assets/profiles/alu_io_0210.png",
  "IS-0108": "/assets/profiles/alu_is_0108.png",
  "IS-0109": "/assets/profiles/alu_is_0109.png",
  "IS-0110": "/assets/profiles/alu_is_0110.png",
  "IS-0111": "/assets/profiles/alu_is_0111.png",
  "IS-0112": "/assets/profiles/alu_is_0112.png",
  "IS-0113": "/assets/profiles/alu_is_0113.png",
  "IS-0115": "/assets/profiles/alu_is_0115.png",
  "IS-0116": "/assets/profiles/alu_is_0116.png",
  "IS-0117": "/assets/profiles/alu_is_0117.png",
  "IS-0118": "/assets/profiles/alu_is_0118.png",
  "IS-0119": "/assets/profiles/alu_is_0119.png",
  "IS-0120": "/assets/profiles/alu_is_0120.png",
  "IS-0121": "/assets/profiles/alu_is_0121.png",
  "IS-0122": "/assets/profiles/alu_is_0122.png",
  "IS-0201": "/assets/profiles/alu_is_0201.png",
  "IS-0202": "/assets/profiles/alu_is_0202.png",
  "IS-0203": "/assets/profiles/alu_is_0203.png",
  "IS-0204": "/assets/profiles/alu_is_0204.png",
  "IS-0205": "/assets/profiles/alu_is_0205.png",
  "IS-0208": "/assets/profiles/alu_is_0208.png",
  "IS-0210": "/assets/profiles/alu_is_0210.png",
  "IS-0211": "/assets/profiles/alu_is_0211.png",
  "IS-0212": "/assets/profiles/alu_is_0212.png",
  "IS-0213": "/assets/profiles/alu_is_0213.png",
  "IS-0214": "/assets/profiles/alu_is_0214.png",
  "IS-0215": "/assets/profiles/alu_is_0215.png",
  "IS-0216": "/assets/profiles/alu_is_0216.png",
  "SB-0101": "/assets/profiles/alu_sb_0101.png",
  "SB-0102": "/assets/profiles/alu_sb_0102.png",
  "SB-0103": "/assets/profiles/alu_sb_0103.png",
  "SB-0105": "/assets/profiles/alu_sb_0105.png",
  "SB-0107": "/assets/profiles/alu_sb_0107.png",
  "SB-0108": "/assets/profiles/alu_sb_0108.png",
  "SB-0109": "/assets/profiles/alu_sb_0109.png",
  "SB-0110": "/assets/profiles/alu_sb_0110.png",
  "SB-0111": "/assets/profiles/alu_sb_0111.png",
  "SB-0112": "/assets/profiles/alu_sb_0112.png",
  "SB-0113": "/assets/profiles/alu_sb_0113.png",
  "SB-0114": "/assets/profiles/alu_sb_0114.png",
  "SB-0115": "/assets/profiles/alu_sb_0115.png",
  "SB-0116": "/assets/profiles/alu_sb_0116.png",
  "SB-0117": "/assets/profiles/alu_sb_0117.png",
  "SB-0118": "/assets/profiles/alu_sb_0118.png",
  "SC-0212": "/assets/profiles/alu_sc_0212.png",
  "SC-X103": "/assets/profiles/alu_sc_x103.png",
  "SC-X104": "/assets/profiles/alu_sc_x104.png",
  "SC-X106": "/assets/profiles/alu_sc_x106.png",
  "SC-X107": "/assets/profiles/alu_sc_x107.png",
  "SC-X108": "/assets/profiles/alu_sc_x108.png",
  "SC-X109": "/assets/profiles/alu_sc_x109.png",
  "SC-X110": "/assets/profiles/alu_sc_x110.png",
  "SC-X202": "/assets/profiles/alu_sc_x202.png",
  "SC-X203": "/assets/profiles/alu_sc_x203.png",
  "SC-X204": "/assets/profiles/alu_sc_x204.png",
  "SC-X205": "/assets/profiles/alu_sc_x205.png",
  "SF-X104": "/assets/profiles/alu_sf_x104.png",
  "SF-X105": "/assets/profiles/alu_sf_x105.png",
  "SF-X106": "/assets/profiles/alu_sf_x106.png",
  "SF-X107": "/assets/profiles/alu_sf_x107.png",
  "SF-X108": "/assets/profiles/alu_sf_x108.png",
  "SF-X109": "/assets/profiles/alu_sf_x109.png",
  "SF-X110": "/assets/profiles/alu_sf_x110.png",
  "SF-X111": "/assets/profiles/alu_sf_x111.png",
  "SO-X201": "/assets/profiles/alu_so_x201.png",
  "SO-X202": "/assets/profiles/alu_so_x202.png",
  "SS-0114": "/assets/profiles/alu_ss_0114.png",
  "SS-0116": "/assets/profiles/alu_ss_0116.png",
  "SS-0121": "/assets/profiles/alu_ss_0121.png",
  "SS-0123": "/assets/profiles/alu_ss_0123.png",
  "SS-0124": "/assets/profiles/alu_ss_0124.png",
  "SS-0140": "/assets/profiles/alu_ss_0140.png",
  "SS-0141": "/assets/profiles/alu_ss_0141.png",
  "SS-0146": "/assets/profiles/alu_ss_0146.png",
  "SS-0147": "/assets/profiles/alu_ss_0147.png",
  "SS-X101": "/assets/profiles/alu_ss_x101.png",
  "SS-X104": "/assets/profiles/alu_ss_x104.png",
  "SS-X105": "/assets/profiles/alu_ss_x105.png",
  "SS-X106": "/assets/profiles/alu_ss_x106.png",
  "SS-X107": "/assets/profiles/alu_ss_x107.png",
  "SS-X108": "/assets/profiles/alu_ss_x108.png",
  "SS-X109": "/assets/profiles/alu_ss_x109.png",
  "SS-X110": "/assets/profiles/alu_ss_x110.png",
  "SS-X111": "/assets/profiles/alu_ss_x111.png",
  "SS-X113": "/assets/profiles/alu_ss_x113.png",
  "SS-X114": "/assets/profiles/alu_ss_x114.png",
  "SS-X115": "/assets/profiles/alu_ss_x115.png",
  "SS-X116": "/assets/profiles/alu_ss_x116.png",
  "SS-X202": "/assets/profiles/alu_ss_x202.png",
  "SS-X205": "/assets/profiles/alu_ss_x205.png",
  "SS-X207": "/assets/profiles/alu_ss_x207.png",
  "SS-X208": "/assets/profiles/alu_ss_x208.png",
  "SS-X209": "/assets/profiles/alu_ss_x209.png",
  "SS-X210": "/assets/profiles/alu_ss_x210.png",
  "SS-X211": "/assets/profiles/alu_ss_x211.png",
  "SS-X212": "/assets/profiles/alu_ss_x212.png",
  "SS-X213": "/assets/profiles/alu_ss_x213.png",
  "SS-X214": "/assets/profiles/alu_ss_x214.png",
  "SS-X215": "/assets/profiles/alu_ss_x215.png",
  "SS-X216": "/assets/profiles/alu_ss_x216.png",
  "SS-X217": "/assets/profiles/alu_ss_x217.png",
  "SS-X218": "/assets/profiles/alu_ss_x218.png",
  "SS-X220": "/assets/profiles/alu_ss_x220.png",
  "SS-X221": "/assets/profiles/alu_ss_x221.png",
  "SS-X222": "/assets/profiles/alu_ss_x222.png",
  "SS-X223": "/assets/profiles/alu_ss_x223.png",
  "020070": "/assets/profiles/alu_mkt_020070.png",
  "020071": "/assets/profiles/alu_mkt_020071.png",
  "020072": "/assets/profiles/alu_mkt_020072.png",
  "020043": "/assets/profiles/alu_mkt_020043.png",
  "020052": "/assets/profiles/alu_mkt_020052.png",
  "020234": "/assets/profiles/alu_mkt_020234.png",
  "AL261": "/assets/profiles/alu_mkt_al261.png",
  "AL262": "/assets/profiles/alu_mkt_al262.png",
  "030131": "/assets/profiles/alu_mkt_030131.png",
  "030064": "/assets/profiles/alu_mkt_030064.png",
  "020292": "/assets/profiles/alu_mkt_020292.png",
  "020291": "/assets/profiles/alu_mkt_020291.png",
  "A10260": "/assets/profiles/alu_mkt_a10260.png",
  "A10259": "/assets/profiles/alu_mkt_a10259.png",
  "A10258": "/assets/profiles/alu_mkt_a10258.png",
  "A10262": "/assets/profiles/alu_mkt_a10262.png",
  "010040": "/assets/profiles/alu_mkt_010040.png",
  "010041": "/assets/profiles/alu_mkt_010041.png",
  "010042": "/assets/profiles/alu_mkt_010042.png",
  "010043": "/assets/profiles/alu_mkt_010043.png",
  "010127": "/assets/profiles/alu_mkt_010127.png",
  "010126": "/assets/profiles/alu_mkt_010126.png",
  "010125": "/assets/profiles/alu_mkt_010125.png",
  "010128": "/assets/profiles/alu_mkt_010128.png",
  "010076": "/assets/profiles/alu_mkt_010076.png",
  "010013": "/assets/profiles/alu_mkt_010013.png",
  "020143": "/assets/profiles/alu_mkt_020143.png",
  "A5-001-12": "/assets/profiles/aluframe_a5_001_12.png",
  "A5-002-12": "/assets/profiles/aluframe_a5_002_12.png",
  "A5-003-12": "/assets/profiles/aluframe_a5_003_12.png",
  "A5-021-12": "/assets/profiles/aluframe_a5_021_12.png",
  "A5-004-12": "/assets/profiles/aluframe_a5_004_12.png",
  "A5-027-12": "/assets/profiles/aluframe_a5_027_12.png",
  "A5-005-12": "/assets/profiles/aluframe_a5_005_12.png",
  "A5-006-12": "/assets/profiles/aluframe_a5_006_12.png",
  "A5-007-12": "/assets/profiles/aluframe_a5_007_12.png",
  "A5-020-15": "/assets/profiles/aluframe_a5_020_15.png",
  "A5-008-11R": "/assets/profiles/aluframe_a5_008_11r.png",
  "A5-008-11": "/assets/profiles/aluframe_a5_008_11r.png",
  "A5-009-11": "/assets/profiles/aluframe_a5_009_11.png",
  "A5-010-10": "/assets/profiles/aluframe_a5_010_10.png",
  "A5-011-12R": "/assets/profiles/aluframe_a5_011_12r.png",
  "A5-011-12": "/assets/profiles/aluframe_a5_011_12r.png",
  "A5-012-11": "/assets/profiles/aluframe_a5_012_11.png",
  "A5-013-11": "/assets/profiles/aluframe_a5_013_11.png",
  "A5-014-10": "/assets/profiles/aluframe_a5_014_10.png",
  "A5-015-08": "/assets/profiles/aluframe_a5_015_08.png",
  "A5-019-14": "/assets/profiles/aluframe_a5_019_14.png",
  "A1-026-15": "/assets/profiles/aluframe_a1_026_15.png",
  "A5-016-12": "/assets/profiles/aluframe_a5_016_12.png",
  "A5-017-12": "/assets/profiles/aluframe_a5_017_12.png",
  "A5-018-12": "/assets/profiles/aluframe_a5_018_12.png",
  "A5-022-15": "/assets/profiles/aluframe_a5_022_15.png",
  "A5-023-15": "/assets/profiles/aluframe_a5_023_15.png",
  "A5-024-15": "/assets/profiles/aluframe_a5_024_15.png",
  "A5-025-15": "/assets/profiles/aluframe_a5_025_15.png",
  "A5-026-15": "/assets/profiles/aluframe_a5_026_15.png",
  "A3-001-12": "/assets/profiles/aluframe_a3_001_12.png",
  "A3-002-12": "/assets/profiles/aluframe_a3_002_12.png",
  "A3-003-12": "/assets/profiles/aluframe_a3_003_12.png",
  "A3-004-12": "/assets/profiles/aluframe_a3_004_12.png",
  "A2-008-15": "/assets/profiles/aluframe_a2_008_15.png",
  "A3-005-12": "/assets/profiles/aluframe_a3_005_12.png",
  "A3-006-12": "/assets/profiles/aluframe_a3_006_12.png",
  "A3-007-12": "/assets/profiles/aluframe_a3_007_12.png",
  "A3-008-12": "/assets/profiles/aluframe_a3_008_12.png",
  "A3-009-12": "/assets/profiles/aluframe_a3_009_12.png",
  "A3-010-12": "/assets/profiles/aluframe_a3_010_12.png",
  "A3-011-12": "/assets/profiles/aluframe_a3_011_12.png",
  "A3-012-12": "/assets/profiles/aluframe_a3_012_12.png",
  "A3-013-12": "/assets/profiles/aluframe_a3_013_12.png",
  "A3-014-12R": "/assets/profiles/aluframe_a3_014_12r.png",
  "A3-014-12": "/assets/profiles/aluframe_a3_014_12r.png",
  "A3-015-12": "/assets/profiles/aluframe_a3_015_12.png",
  "S1-006-24": "/assets/profiles/aluframe_s1_006_24.png",
  "S1-005-24": "/assets/profiles/aluframe_s1_005_24.png",
  "S1-004-11": "/assets/profiles/aluframe_s1_004_11.png",
  "S1-008-15": "/assets/profiles/aluframe_s1_008_15.png",
  "S1-009-12": "/assets/profiles/aluframe_s1_009_12.png",
  "S1-007-12": "/assets/profiles/aluframe_s1_007_12.png",
  "S1-011-20": "/assets/profiles/aluframe_s1_011_20.png",
  "S1-012-15": "/assets/profiles/aluframe_s1_012_15.png",
  "S1-010-15": "/assets/profiles/aluframe_s1_010_15.png",
  "S1-002-15": "/assets/profiles/aluframe_s1_002_15.png",
  "S1-003-15": "/assets/profiles/aluframe_s1_003_15.png",
  "S1-001-15": "/assets/profiles/aluframe_s1_001_15.png",
  "A6-001-12": "/assets/profiles/aluframe_a6_001_12.png",
  "A1-021-12": "/assets/profiles/aluframe_a1_021_12.png",
  "A6-002-11": "/assets/profiles/aluframe_a6_002_11.png",
  "16447R": "/assets/profiles/aluframe_16447r.png",
  "16448R": "/assets/profiles/aluframe_16448r.png",
  "16451R": "/assets/profiles/aluframe_16451r.png",
  "16452R": "/assets/profiles/aluframe_16452r.png",
  "16453R": "/assets/profiles/aluframe_16453r.png",
  "A4-001-15": "/assets/profiles/aluframe_a4_001_15.png",
  "A4-002-15": "/assets/profiles/aluframe_a4_002_15.png",
  "A4-003-12": "/assets/profiles/aluframe_a4_003_12.png",
  "A4-004-12": "/assets/profiles/aluframe_a4_004_12.png",
  "A1-001-15": "/assets/profiles/aluframe_a1_001_15.png",
  "A1-002-15": "/assets/profiles/aluframe_a1_002_15.png",
  "A1-003-15R": "/assets/profiles/aluframe_a1_003_15r.png",
  "A1-003-15": "/assets/profiles/aluframe_a1_003_15r.png",
  "A1-004-15": "/assets/profiles/aluframe_a1_004_15.png",
  "A1-005-15": "/assets/profiles/aluframe_a1_005_15.png",
  "A1-020-13": "/assets/profiles/aluframe_a1_020_13.png",
  "A1-032-12": "/assets/profiles/aluframe_a1_032_12.png",
  "A1-027-15": "/assets/profiles/aluframe_a1_027_15.png",
  "A1-006-15": "/assets/profiles/aluframe_a1_006_15.png",
  "A1-007-15": "/assets/profiles/aluframe_a1_007_15.png",
  "A1-019-12": "/assets/profiles/aluframe_a1_019_12.png",
  "A1-008-15": "/assets/profiles/aluframe_a1_008_15.png",
  "A1-028-15": "/assets/profiles/aluframe_a1_028_15.png",
  "A1-029-15": "/assets/profiles/aluframe_a1_029_15.png",
  "A1-030-15": "/assets/profiles/aluframe_a1_030_15.png",
  "A1-009-15": "/assets/profiles/aluframe_a1_009_15.png",
  "A1-010-19": "/assets/profiles/aluframe_a1_010_19.png",
  "A1-036-15": "/assets/profiles/aluframe_a1_036_15.png",
  "A1-034-20": "/assets/profiles/aluframe_a1_034_20.png",
  "A1-035-20": "/assets/profiles/aluframe_a1_035_20.png",
  "A1-011-14R": "/assets/profiles/aluframe_a1_011_14r.png",
  "A1-011-14": "/assets/profiles/aluframe_a1_011_14r.png",
  "A1-012-14": "/assets/profiles/aluframe_a1_012_14.png",
  "A1-013-14R": "/assets/profiles/aluframe_a1_013_14r.png",
  "A1-013-14": "/assets/profiles/aluframe_a1_013_14r.png",
  "A1-014-14": "/assets/profiles/aluframe_a1_014_14.png",
  "A1-015-15R": "/assets/profiles/aluframe_a1_015_15r.png",
  "A1-015-15": "/assets/profiles/aluframe_a1_015_15r.png",
  "A1-016-15": "/assets/profiles/aluframe_a1_016_15.png",
  "A1-017-11": "/assets/profiles/aluframe_a1_017_11.png",
  "A1-018-11": "/assets/profiles/aluframe_a1_018_11.png",
  "A1-022-15": "/assets/profiles/aluframe_a1_022_15.png",
  "A1-023-12": "/assets/profiles/aluframe_a1_023_12.png",
  "A1-024-17": "/assets/profiles/aluframe_a1_024_17.png",
  "A1-025-13": "/assets/profiles/aluframe_a1_025_13.png",
  "A1-031-20": "/assets/profiles/aluframe_a1_031_20.png",
  "A2-001-15": "/assets/profiles/aluframe_a2_001_15.png",
  "A2-002-15": "/assets/profiles/aluframe_a2_002_15.png",
  "A2-022-15": "/assets/profiles/aluframe_a2_022_15.png",
  "A2-003-15": "/assets/profiles/aluframe_a2_003_15.png",
  "A2-004-15": "/assets/profiles/aluframe_a2_004_15.png",
  "A2-005-15": "/assets/profiles/aluframe_a2_005_15.png",
  "A2-006-15R": "/assets/profiles/aluframe_a2_006_15r.png",
  "A2-006-15": "/assets/profiles/aluframe_a2_006_15r.png",
  "A2-007-15": "/assets/profiles/aluframe_a2_007_15.png",
  "A2-009-15": "/assets/profiles/aluframe_a2_009_15.png",
  "A2-010-15": "/assets/profiles/aluframe_a2_010_15.png",
  "A2-011-18": "/assets/profiles/aluframe_a2_011_18.png",
  "A2-012-12": "/assets/profiles/aluframe_a2_012_12.png",
  "A2-021-12": "/assets/profiles/aluframe_a2_021_12.png",
  "A2-013-15": "/assets/profiles/aluframe_a2_013_15.png",
  "A2-014-15": "/assets/profiles/aluframe_a2_014_15.png",
  "A2-015-12": "/assets/profiles/aluframe_a2_015_12.png",
  "A2-016-12": "/assets/profiles/aluframe_a2_016_12.png",
  "A2-017-12": "/assets/profiles/aluframe_a2_017_12.png",
  "A2-018-14": "/assets/profiles/aluframe_a2_018_14.png",
  "A2-019-15": "/assets/profiles/aluframe_a2_019_15.png",
  "A3-016-09": "/assets/profiles/aluframe_a3_016_09.png",
  "A2-020-15": "/assets/profiles/aluframe_a2_020_15.png",
  "15891R": "/assets/profiles/aluframe_15891r.png",
  "16457R": "/assets/profiles/aluframe_16457r.png"
};

const THAI_CHAR_RE = /[ก-๙]/;

const ALUMET_SHARED_CODES = new Set<string>([
  "030038", "4011", "4012", "4016", "2006", "4017", "2005", "030065", "010129",
  "A30274", "A10261", "010009", "010010", "2044", "310004", "AG659", "434",
  "259", "4001", "4002", "4003", "4010", "4394", "4484", "4800", "4799",
  "4112", "4869", "4870", "4871", "4872", "4004", "4005", "4006", "020070",
  "020071", "020072", "14008", "14009", "14010", "020043", "020052", "13001",
  "4013", "4014", "4015", "4018", "020234", "14003", "14004", "14005", "14007",
  "2001", "5080", "5076", "5005", "AL261", "5025", "AL262", "030131", "030064",
  "5008", "5009", "5499", "9296", "9295",
  "3012", "3013", "3014", "3015", "3016", "3017", "3018", "3019", "3058",
  "3063", "3064", "3116", "3001", "3002", "3003", "3004", "3005", "3006",
  "3067", "3026", "3027", "3020", "3030", "3031", "3032", "020292", "020291",
  "3325", "3047", "3062", "A10260", "A10259", "A10258", "A10262", "010040",
  "010041", "010042", "010043", "010127", "010126", "010125", "010128",
  "3344", "3060", "3061", "4024",
  "2003", "3097", "3174", "010076", "3185", "3092", "3094", "3096", "3093",
  "010013", "020143", "3095", "3545", "3546",
]);

function codeMatchesBrand(cleanCode: string, brandKey?: string | null): boolean {
  const upper = cleanCode.toUpperCase();
  if (upper.startsWith("MS-")) return true;
  const bk = (brandKey ?? "").trim().toUpperCase();
  if (!bk || bk === "ALL" || bk === "CUSTOM") return true;
  switch (bk) {
    case "MARKET":
      return THAI_CHAR_RE.test(cleanCode);
    case "ORM":
      return cleanCode.startsWith("8");
    case "SCHIMMER":
      return upper.startsWith("B");
    case "ALUMET":
      return (
        upper.startsWith("SS-") ||
        upper.startsWith("SC-") ||
        upper.startsWith("SF-") ||
        upper.startsWith("SB-") ||
        upper.startsWith("SO-") ||
        upper.startsWith("IS-") ||
        upper.startsWith("IO-") ||
        upper.startsWith("IC-") ||
        upper.startsWith("IF-") ||
        upper.startsWith("PS-") ||
        upper.startsWith("PC-") ||
        upper.startsWith("PF-") ||
        ALUMET_SHARED_CODES.has(upper)
      );
    case "SMART_PLUS":
      return cleanCode.startsWith("151") || cleanCode.startsWith("152");
    case "UAI":
      return upper.startsWith("SLI-") || cleanCode === "27490";
    case "FUJI":
      return upper.startsWith("F7");
    case "ALUFRAME":
      return (
        cleanCode.startsWith("156") ||
        cleanCode.startsWith("158") ||
        cleanCode.startsWith("159") ||
        cleanCode.startsWith("160") ||
        cleanCode.startsWith("164") ||
        cleanCode === "42029" ||
        upper.startsWith("A1-") ||
        upper.startsWith("A2-") ||
        upper.startsWith("A3-") ||
        upper.startsWith("A4-") ||
        upper.startsWith("A5-") ||
        upper.startsWith("A6-") ||
        upper.startsWith("S1-")
      );
    default:
      return true;
  }
}

const MARKET_HARDWARE_CODE_IMAGES: Record<string, string> = {
  "MKT-SL-RLR": "/assets/hardware/mkt_sl_rlr.jpg",
  "MKT-SL-LCK": "/assets/hardware/mkt_sl_lck.jpg",
  "MKT-SL-KEY": "/assets/hardware/mkt_sl_key.jpg",
  "MKT-SL-KEY2": "/assets/hardware/mkt_sl_key2.jpg",
  "MKT-SL-DMY": "/assets/hardware/mkt_sl_dmy.jpg",
  "MKT-SL-DMY0": "/assets/hardware/mkt_sl_dmy0.jpg",
  "MKT-SL-BMP": "/assets/hardware/mkt_sl_bmp.jpg",
  "MKT-SL-BMP-SQ": "/assets/hardware/mkt_sl_bmp_sq.jpg",
  "MKT-SL-ILK": "/assets/hardware/mkt_sl_ilk.jpg",
  "MKT-UN-HNG": "/assets/hardware/mkt_un_hng.jpg",
  "MKT-UN-HDL": "/assets/hardware/mkt_un_hdl_l.jpg",
  "MKT-UN-HDL-R": "/assets/hardware/mkt_un_hdl_r.jpg",
  "MKT-SW-CLS": "/assets/hardware/mkt_sw_cls.jpg",
  "MKT-SW-BLT": "/assets/hardware/mkt_sw_blt.jpg",
  "MKT-SW-LCK": "/assets/hardware/mkt_hg_lck.jpg",
  "MKT-SW-HDL": "/assets/hardware/mkt_sw_hdl.jpg",
  "MKT-HG-RLR": "/assets/hardware/mkt_hg_rlr.jpg",
  "MKT-HG-GID": "/assets/hardware/mkt_hg_gid.jpg",
  "MKT-HG-LCK": "/assets/hardware/mkt_hg_lck.jpg",
  "MKT-RUB-01": "/assets/hardware/mkt_rub_01.jpg",
  "MKT-RUB-02": "/assets/hardware/mkt_rub_02.jpg",
  "MKT-RUB-04": "/assets/hardware/mkt_rub_04.jpg",
  "MKT-RUB-05": "/assets/hardware/mkt_rub_05.jpg",
  "MKT-RUB-06": "/assets/hardware/mkt_rub_06.jpg",
  "MKT-RUB-07": "/assets/hardware/mkt_rub_07.jpg",
  "MKT-RUB-10": "/assets/hardware/mkt_rub_10.jpg",
  "MKT-LOUV-SET": "/assets/profiles/alu_io_0208.png",
  "AUTO-OP-1": "/assets/hardware/auto_op.jpg",
  "AUTO-OP-2": "/assets/hardware/auto_op.jpg",
  "AUTO-SNS": "/assets/hardware/auto_sns.jpg",
  "AUTO-CLMP": "/assets/hardware/auto_clmp.jpg",
  "AUTO-GUIDE": "/assets/hardware/mkt_hg_gid.jpg",
  "GEN-SIL-01": "/assets/hardware/gen_sil_01.jpg",
};

const DISTINCT_PROFILE_BRAND_ORDER = [
  "ALUMET",
  "ORM",
  "SCHIMMER",
  "SMART_PLUS",
  "UAI",
  "FUJI",
  "ALUFRAME",
  "MARKET",
] as const;

export function inferBrandForWebProfileCode(cleanCode: string): string | null {
  const clean = cleanCode.trim();
  if (!clean) return null;
  const upper = clean.toUpperCase();
  if (upper.startsWith("MS-")) return null;
  for (const bk of DISTINCT_PROFILE_BRAND_ORDER) {
    if (codeMatchesBrand(clean, bk)) return bk;
  }
  return null;
}

export function resolveWebHardwareImage(
  code?: string | null,
  name?: string | null,
  customImageUrl?: string | null
): string {
  const custom = sanitizeStudioCustomImageUrl(customImageUrl);
  if (custom) return custom;

  const rawClean = typeof code === "string" ? code.trim() : "";
  const strippedClean = rawClean.replace(/-(WHT|BLK|SLV|BRN|BRZ|GRY|RAW|SS|PS)$/i, "");
  const cleanName = typeof name === "string" ? name.trim() : "";
  for (const cleanCode of [rawClean, ...(strippedClean !== rawClean ? [strippedClean] : [])]) {
    if (!cleanCode) continue;
    const upper = cleanCode.toUpperCase();
    if (upper === "MKT-SL-BMP" && cleanName.includes("เหลี่ยม")) {
      return "/assets/hardware/mkt_sl_bmp_sq.jpg";
    }
    if (upper === "MKT-UN-HDL" && cleanName.includes("ขวา")) {
      return "/assets/hardware/mkt_un_hdl_r.jpg";
    }
    if (MARKET_HARDWARE_CODE_IMAGES[upper]) return MARKET_HARDWARE_CODE_IMAGES[upper];
    if (CATALOG_HARDWARE_IMAGES[upper]) return CATALOG_HARDWARE_IMAGES[upper];
    if (ALUPRO_HARDWARE_CODES[upper]) return ALUPRO_HARDWARE_CODES[upper];
  }

  const hay = `${strippedClean} ${cleanName}`.toLowerCase().trim();
  if (hay) {
    for (const [kw, file] of ALUPRO_HARDWARE_KEYWORDS) {
      if (hay.includes(kw)) return file;
    }
  }
  return "";
}

export function resolveWebProfileImage(
  code?: string | null,
  brandKey?: string | null,
  customImageUrl?: string | null
): string {
  const custom = sanitizeStudioCustomImageUrl(customImageUrl);
  if (custom) return custom;

  const cleanCode = typeof code === "string" ? code.trim() : "";
  if (!cleanCode) return "";

  const candidates = cleanCode.includes("/")
    ? [
        cleanCode,
        ...cleanCode
          .split("/")
          .map((p) => p.trim())
          .filter(Boolean),
      ]
    : [cleanCode];

  for (const cand of candidates) {
    const matchesRequested = codeMatchesBrand(cand, brandKey);
    const inferredBrand = inferBrandForWebProfileCode(cand);
    if (!matchesRequested && !inferredBrand) continue;

    const upper = cand.toUpperCase();
    if (CUSTOM_PROFILE_OVERRIDES[upper]) return CUSTOM_PROFILE_OVERRIDES[upper];
    if (ALUPRO_PROFILE_IMAGES[upper]) return ALUPRO_PROFILE_IMAGES[upper];
  }
  return "";
}
