import 'package:flutter/material.dart';

/// ArgonDesign Tokens - Calm, Premium, Minimal Charcoal Aesthetic
/// Replaces harsh neon colors with a charcoal-to-black gradient (#0B0B0D to #18181B),
/// refined white/silver text, and an ice-white accent.
class ArgonColors {
  // Charcoal-to-Black Theme Backgrounds
  static const Color background = Color(0xFF0B0B0D);
  static const Color charcoalStart = Color(0xFF0B0B0D);
  static const Color charcoalEnd = Color(0xFF18181B);
  
  // Surfaces & Glass bases
  static const Color surfaceDark = Color(0xFF111114);
  static const Color surfaceCard = Color(0xFF18181C);
  static const Color surfaceElevated = Color(0xFF222228);
  static const Color surfaceSolid = Color(0xFF141417); // Fallback when reduce transparency is ON
  
  // Ice-White & Platinum Accents (replaces neon purple/cyan)
  static const Color iceWhite = Color(0xFFF4F6F8);
  static const Color accentIce = Color(0xFFF4F6F8);
  static const Color accentSilver = Color(0xFFD1D5DB);
  static const Color silver = Color(0xFFD1D5DB);
  static const Color coolGray = Color(0xFF94A3B8);
  static const Color mintGreen = Color(0xFF34D399);
  static const Color accentPrimary = Color(0xFFF1F5F9); // Clean ice-white primary accent

  // Backward compatibility tokens mapped to calm, premium metallic accents
  static const Color argonViolet = Color(0xFF8A99AD);
  static const Color argonVioletDark = Color(0xFF475569);
  static const Color argonCyan = Color(0xFFF1F5F9); // Clean ice-white
  static const Color argonCyanLight = Color(0xFFFFFFFF);
  static const Color argonPink = Color(0xFF94A3B8);
  
  // Gradients
  static const LinearGradient charcoalGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [charcoalStart, charcoalEnd],
  );

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFFFFF), Color(0xFF94A3B8)],
  );

  static const LinearGradient glowGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0x18FFFFFF),
      Color(0x0AFFFFFF),
      Colors.transparent,
    ],
  );

  // Text Hierarchy
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB4B4B8);
  static const Color textMuted = Color(0xFF707075);
  
  // Glass borders and specular lines (1px white border ~16-18%, bright specular highlight)
  static const Color borderLight = Color(0x28FFFFFF);
  static const Color borderSubtle = Color(0x14FFFFFF);
  static const Color specularHighlight = Color(0x40FFFFFF);
  
  // Status Colors
  static const Color success = Color(0xFF00E676); // Clean mint green
  static const Color warning = Color(0xFFFFB74D); // Amber
  static const Color error = Color(0xFFFF5252);   // Coral red

  // ==========================================
  // LIGHT THEME (WARM IVORY & GOLD) TOKENS
  // ==========================================
  static const Color lightBackground = Color(0xFFFBF8F1);
  static const Color lightBackgroundSecondary = Color(0xFFF5F0E6);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceCard = Color(0xFFFFFFFF);
  static const Color lightSurfaceElevated = Color(0xFFF7F5EE);
  static const Color lightSurfaceSolid = Color(0xFFFAF7F0);

  // Light Theme Text Hierarchy (Near-black and softer grey - WCAG AA compliant)
  static const Color lightTextPrimary = Color(0xFF1B1A17);
  static const Color lightTextSecondary = Color(0xFF5C5954);
  static const Color lightTextMuted = Color(0xFF8A867E);

  // Gold Accents (Light & Dark theme gold options)
  static const Color gold = Color(0xFFC9A24B);
  static const Color goldLight = Color(0xFFE2C87A);
  static const Color goldDeep = Color(0xFF96701B); // High contrast on white (>= 4.5:1)
  static const Color goldAccent = Color(0xFFB8912F);

  // Light Liquid Glass Borders & Specular
  static const Color lightBorderLight = Color(0x33C9A24B); // Translucent gold edge
  static const Color lightBorderSubtle = Color(0x1AC9A24B);
  static const Color lightSpecularHighlight = Color(0x60FFFFFF);

  static const LinearGradient goldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [goldLight, gold, goldDeep],
  );

  static const LinearGradient lightWarmGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFBF8F1), Color(0xFFF5F0E6)],
  );

  // ==========================================
  // LIGHT THEME (WHITE & FOREST GREEN) TOKENS
  // ==========================================
  static const Color forestGreenBackground = Color(0xFFF6FAF7);
  static const Color forestGreenBackgroundSecondary = Color(0xFFEDF5EF);
  static const Color forestGreenSurfaceCard = Color(0xFFFFFFFF);
  static const Color forestGreenSurfaceElevated = Color(0xFFF0F7F2);
  static const Color forestGreenSurfaceSolid = Color(0xFFFAFDFB);
  static const Color forestGreenTextPrimary = Color(0xFF131A15);
  static const Color forestGreenTextSecondary = Color(0xFF4A594F);
  static const Color forestGreenTextMuted = Color(0xFF76877C);
  static const Color forestGreen = Color(0xFF2E7D4F);
  static const Color forestGreenLight = Color(0xFF43A047);
  static const Color forestGreenDeep = Color(0xFF1F5D3A);
  static const Color forestGreenBorderLight = Color(0x332E7D4F);
  static const Color forestGreenBorderSubtle = Color(0x1A2E7D4F);
  static const Color forestGreenSpecularHighlight = Color(0x60FFFFFF);

  static const LinearGradient forestGreenGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [forestGreenLight, forestGreen, forestGreenDeep],
  );

  // ==========================================
  // DARK THEME (BLACK & PURPLE) TOKENS
  // ==========================================
  static const Color purpleDarkBackground = Color(0xFF07050A);
  static const Color purpleDarkBackgroundSecondary = Color(0xFF0C0812);
  static const Color purpleDarkSurfaceCard = Color(0xFF120C1C);
  static const Color purpleDarkSurfaceElevated = Color(0xFF1D142E);
  static const Color purpleDarkSurfaceSolid = Color(0xFF140E20);
  static const Color purpleDarkTextPrimary = Color(0xFFFFFFFF);
  static const Color purpleDarkTextSecondary = Color(0xFFBDB4CC);
  static const Color purpleDarkTextMuted = Color(0xFF7D728F);
  static const Color purpleAccent = Color(0xFF8B5CF6);
  static const Color purpleLight = Color(0xFFA78BFA);
  static const Color purpleDeep = Color(0xFF6D28D9);
  static const Color purpleBorderLight = Color(0x338B5CF6);
  static const Color purpleBorderSubtle = Color(0x1A8B5CF6);
  static const Color purpleSpecularHighlight = Color(0x40A78BFA);

  static const LinearGradient purpleGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [purpleLight, purpleAccent, purpleDeep],
  );

  // ==========================================
  // DARK THEME (OBSIDIAN BLOOM) TOKENS
  // ==========================================
  static const Color obsidianBloomBackground = Color(0xFF071A14);
  static const Color obsidianBloomBackgroundSecondary = Color(0xFF0B211A);
  static const Color obsidianBloomSurfaceCard = Color(0xFF10271F);
  static const Color obsidianBloomSurfaceElevated = Color(0xFF17362B);
  static const Color obsidianBloomSurfaceSolid = Color(0xFF0D201A);
  static const Color obsidianBloomAccent = Color(0xFF36C98A);
  static const Color obsidianBloomSecondary = Color(0xFFA4C7A8);
  static const Color obsidianBloomTextPrimary = Color(0xFFF0FAF4);
  static const Color obsidianBloomTextSecondary = Color(0xFFA4C7A8);
  static const Color obsidianBloomTextMuted = Color(0xFF6B907D);
  static const Color obsidianBloomBorderLight = Color(0x3D36C98A);
  static const Color obsidianBloomBorderSubtle = Color(0x1F36C98A);
  static const Color obsidianBloomSpecularHighlight = Color(0x4DA4C7A8);

  static const LinearGradient obsidianBloomGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF5EE8AE), obsidianBloomAccent, Color(0xFF1D8C5E)],
  );

  // ==========================================
  // DARK THEME (ARGON FESTIVE) TOKENS
  // ==========================================
  static const Color festiveBackground = Color(0xFF160709);
  static const Color festiveBackgroundSecondary = Color(0xFF260C12);
  static const Color festiveAccent = Color(0xFFE5394F);
  static const Color festiveSecondaryAccent = Color(0xFFFF7180);
  static const Color festiveTextPrimary = Color(0xFFFFF8F6);
  static const Color festiveTextSecondary = Color(0xFFC9AEB2);
  static const Color festiveTextMuted = Color(0xFF96757A);
  static const Color festiveSurfaceCard = Color(0xFF32151C);
  static const Color festiveSurfaceElevated = Color(0xFF4A202A);
  static const Color festiveSurfaceSolid = Color(0xFF1F090E);
  static const Color festiveGlass = Color(0xCC4A202A);
  static const Color festiveSnowWhite = Color(0xFFFFFFFF);
  static const Color festiveBorderLight = Color(0x47FF7180);
  static const Color festiveBorderSubtle = Color(0x28E5394F);
  static const Color festiveSpecularHighlight = Color(0x55FFFFFF);

  static const LinearGradient festiveGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [festiveSecondaryAccent, festiveAccent, Color(0xFFB31D32)],
  );

  // ==========================================
  // DARK THEME (ROYAL AURUM) TOKENS
  // ==========================================
  static const Color royalAurumBackground = Color(0xFF160509);
  static const Color royalAurumBackgroundSecondary = Color(0xFF230811);
  static const Color royalAurumSurfaceCard = Color(0xFF2B0B15);
  static const Color royalAurumSurfaceElevated = Color(0xFF3B101D);
  static const Color royalAurumSurfaceSolid = Color(0xFF1C060D);
  static const Color royalAurumGlass = Color(0xCC350E1A);
  static const Color royalAurumAccent = Color(0xFFE6C16E);
  static const Color royalAurumChampagneLight = Color(0xFFF6E3AC);
  static const Color royalAurumRubyGlow = Color(0xFF9E1C3F);
  static const Color royalAurumTextPrimary = Color(0xFFFFF7E8);
  static const Color royalAurumTextSecondary = Color(0xFFE8D0A0);
  static const Color royalAurumTextMuted = Color(0xFFA7887D);
  static const Color royalAurumBorderLight = Color(0x52E6C16E);
  static const Color royalAurumBorderSubtle = Color(0x29E6C16E);
  static const Color royalAurumSpecularHighlight = Color(0x55F6E3AC);

  static const LinearGradient royalAurumGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [royalAurumChampagneLight, royalAurumAccent, Color(0xFFB3842B)],
  );

  static const LinearGradient royalAurumRubyToGoldGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [royalAurumRubyGlow, Color(0xFFD68D45), royalAurumChampagneLight],
  );

  // ==========================================
  // AURORA (DARK & LIGHT) TOKENS - 3b & 3c
  // ==========================================
  static const Color auroraDarkBgTop = Color(0xFF060A14);
  static const Color auroraDarkBgBottom = Color(0xFF0B1224);
  static const Color auroraDarkSurfaceCard = Color(0xFF101A30);
  static const Color auroraDarkSurfaceElevated = Color(0xFF162442);
  static const Color auroraDarkSurfaceSolid = Color(0xFF0D1528);
  static const Color auroraTeal = Color(0xFF2EE6C5);
  static const Color auroraGreen = Color(0xFF7CFFB2);
  static const Color auroraViolet = Color(0xFF8B5CFF);
  static const Color auroraMagenta = Color(0xFFFF5CAA);
  static const Color auroraDarkTextPrimary = Color(0xFFF0F7FF);
  static const Color auroraDarkTextSecondary = Color(0xFFB8CCE0);
  static const Color auroraDarkTextMuted = Color(0xFF7C92AD);

  static const LinearGradient auroraDarkGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [auroraTeal, auroraGreen, auroraViolet],
  );

  static const Color auroraLightBg = Color(0xFFF1FBF9);
  static const Color auroraLightBgSecondary = Color(0xFFE2F5F1);
  static const Color auroraLightSurfaceCard = Color(0xFFFFFFFF);
  static const Color auroraLightSurfaceElevated = Color(0xFFEAF8F5);
  static const Color auroraLightAccent = Color(0xFF0B8F7C);
  static const Color auroraLightSecondary = Color(0xFF059669);
  static const Color auroraLightTextPrimary = Color(0xFF0C2126);
  static const Color auroraLightTextSecondary = Color(0xFF38555C);
  static const Color auroraLightTextMuted = Color(0xFF54737A);

  static const LinearGradient auroraLightGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0B8F7C), Color(0xFF10B981), Color(0xFF6366F1)],
  );

  // ==========================================
  // EMBER (DARK & LIGHT) TOKENS
  // ==========================================
  static const Color emberDarkBg = Color(0xFF120908);
  static const Color emberDarkBgSecondary = Color(0xFF1C0E0C);
  static const Color emberDarkCard = Color(0xFF251310);
  static const Color emberDarkElevated = Color(0xFF331B16);
  static const Color emberDarkAccent = Color(0xFFF97316);
  static const Color emberDarkSecondary = Color(0xFFFB7185);
  static const Color emberDarkTextPrimary = Color(0xFFFFF7F2);
  static const Color emberDarkTextSecondary = Color(0xFFE4BFB3);
  static const Color emberDarkTextMuted = Color(0xFFAD8377);

  static const Color emberLightBg = Color(0xFFFDF6F0);
  static const Color emberLightBgSecondary = Color(0xFFF7E9DC);
  static const Color emberLightCard = Color(0xFFFFFFFF);
  static const Color emberLightElevated = Color(0xFFFBF0E6);
  static const Color emberLightAccent = Color(0xFFC2410C);
  static const Color emberLightSecondary = Color(0xFFD97706);
  static const Color emberLightTextPrimary = Color(0xFF24120B);
  static const Color emberLightTextSecondary = Color(0xFF5F4035);
  static const Color emberLightTextMuted = Color(0xFF7D5B4E);

  // ==========================================
  // LAGOON (DARK & LIGHT) TOKENS
  // ==========================================
  static const Color lagoonDarkBg = Color(0xFF05121A);
  static const Color lagoonDarkBgSecondary = Color(0xFF081C28);
  static const Color lagoonDarkCard = Color(0xFF0D2534);
  static const Color lagoonDarkElevated = Color(0xFF143347);
  static const Color lagoonDarkAccent = Color(0xFF22D3EE);
  static const Color lagoonDarkSecondary = Color(0xFF2DD4BF);
  static const Color lagoonDarkTextPrimary = Color(0xFFECFAFE);
  static const Color lagoonDarkTextSecondary = Color(0xFFABD4E2);
  static const Color lagoonDarkTextMuted = Color(0xFF71A2B4);

  static const Color lagoonLightBg = Color(0xFFEFF9FC);
  static const Color lagoonLightBgSecondary = Color(0xFFE1F2F7);
  static const Color lagoonLightCard = Color(0xFFFFFFFF);
  static const Color lagoonLightElevated = Color(0xFFE8F6FA);
  static const Color lagoonLightAccent = Color(0xFF0284C7);
  static const Color lagoonLightSecondary = Color(0xFF0D9488);
  static const Color lagoonLightTextPrimary = Color(0xFF09222E);
  static const Color lagoonLightTextSecondary = Color(0xFF3B5B6B);
  static const Color lagoonLightTextMuted = Color(0xFF56788A);

  // ==========================================
  // ARCTIC MOSS (DARK & LIGHT) TOKENS
  // ==========================================
  static const Color arcticMossDarkBg = Color(0xFF0D1412);
  static const Color arcticMossDarkBgSecondary = Color(0xFF131D1A);
  static const Color arcticMossDarkCard = Color(0xFF192622);
  static const Color arcticMossDarkElevated = Color(0xFF22332D);
  static const Color arcticMossDarkAccent = Color(0xFF76B893);
  static const Color arcticMossDarkSecondary = Color(0xFF93C5B4);
  static const Color arcticMossDarkTextPrimary = Color(0xFFEEF5F1);
  static const Color arcticMossDarkTextSecondary = Color(0xFFB6C9BE);
  static const Color arcticMossDarkTextMuted = Color(0xFF7D978A);

  static const Color arcticMossLightBg = Color(0xFFF2F6F4);
  static const Color arcticMossLightBgSecondary = Color(0xFFE5EDE9);
  static const Color arcticMossLightCard = Color(0xFFFFFFFF);
  static const Color arcticMossLightElevated = Color(0xFFEBF2EE);
  static const Color arcticMossLightAccent = Color(0xFF2D6A4F);
  static const Color arcticMossLightSecondary = Color(0xFF40916C);
  static const Color arcticMossLightTextPrimary = Color(0xFF132019);
  static const Color arcticMossLightTextSecondary = Color(0xFF41594D);
  static const Color arcticMossLightTextMuted = Color(0xFF5B7568);

  // ==========================================
  // NEBULA, RISO, SEIGAIHA, CHESTERFIELD TOKENS
  // ==========================================
  static const Color nebulaBg = Color(0xFF070816);
  static const Color nebulaBgSecondary = Color(0xFF0E0F29);
  static const Color nebulaCard = Color(0xFF151738);
  static const Color nebulaElevated = Color(0xFF1F2250);
  static const Color nebulaAccent = Color(0xFFA855F7);
  static const Color nebulaSecondary = Color(0xFF38BDF8);
  static const Color nebulaTextPrimary = Color(0xFFF3F1FF);
  static const Color nebulaTextSecondary = Color(0xFFC5BEEA);
  static const Color nebulaTextMuted = Color(0xFF8B85B8);

  static const Color risoLightBg = Color(0xFFFAF7F0);
  static const Color risoLightBgSecondary = Color(0xFFF2ECE0);
  static const Color risoLightCard = Color(0xFFFFFFFF);
  static const Color risoLightElevated = Color(0xFFF6F0E4);
  static const Color risoLightAccent = Color(0xFFE11D48);
  static const Color risoLightSecondary = Color(0xFF2563EB);
  static const Color risoLightYellow = Color(0xFFEAB308);
  static const Color risoLightTextPrimary = Color(0xFF18181B);
  static const Color risoLightTextSecondary = Color(0xFF4A4A55);
  static const Color risoLightTextMuted = Color(0xFF686875);

  static const Color risoNightBg = Color(0xFF11131D);
  static const Color risoNightBgSecondary = Color(0xFF181B29);
  static const Color risoNightCard = Color(0xFF1E2233);
  static const Color risoNightElevated = Color(0xFF282D42);
  static const Color risoNightAccent = Color(0xFFFB7185);
  static const Color risoNightSecondary = Color(0xFF38BDF8);
  static const Color risoNightTextPrimary = Color(0xFFF9FAFB);
  static const Color risoNightTextSecondary = Color(0xFFC4CBD9);
  static const Color risoNightTextMuted = Color(0xFF8792A8);

  static const Color seigaihaLightBg = Color(0xFFF4F7FA);
  static const Color seigaihaLightBgSecondary = Color(0xFFE8EEF5);
  static const Color seigaihaLightCard = Color(0xFFFFFFFF);
  static const Color seigaihaLightElevated = Color(0xFFEDF2F8);
  static const Color seigaihaLightAccent = Color(0xFF1D4ED8);
  static const Color seigaihaLightSecondary = Color(0xFF0F766E);
  static const Color seigaihaLightTextPrimary = Color(0xFF101B2D);
  static const Color seigaihaLightTextSecondary = Color(0xFF41526B);
  static const Color seigaihaLightTextMuted = Color(0xFF5F708A);

  static const Color seigaihaDarkBg = Color(0xFF081121);
  static const Color seigaihaDarkBgSecondary = Color(0xFF0D1930);
  static const Color seigaihaDarkCard = Color(0xFF12213D);
  static const Color seigaihaDarkElevated = Color(0xFF1A2E52);
  static const Color seigaihaDarkAccent = Color(0xFF60A5FA);
  static const Color seigaihaDarkSecondary = Color(0xFF2DD4BF);
  static const Color seigaihaDarkTextPrimary = Color(0xFFF1F5FF);
  static const Color seigaihaDarkTextSecondary = Color(0xFFBAC8E3);
  static const Color seigaihaDarkTextMuted = Color(0xFF7E93BA);

  static const Color chesterfieldBg = Color(0xFF170908);
  static const Color chesterfieldBgSecondary = Color(0xFF230F0D);
  static const Color chesterfieldCard = Color(0xFF2E1411);
  static const Color chesterfieldElevated = Color(0xFF3D1C17);
  static const Color chesterfieldAccent = Color(0xFFD4A24E);
  static const Color chesterfieldSecondary = Color(0xFFE8C178);
  static const Color chesterfieldTextPrimary = Color(0xFFFDF5EC);
  static const Color chesterfieldTextSecondary = Color(0xFFDDC4B0);
  static const Color chesterfieldTextMuted = Color(0xFFA88974);
}
