"""Bilingual i18n catalog for Vixen OS v2.0 (Levantine Shami Arabic + English)."""
from __future__ import annotations

import os
from typing import Dict, Optional

MESSAGES: Dict[str, Dict[str, str]] = {
    "app_title": {"en": "Vixen OS Control Center", "ar": "مركز تحكم Vixen OS"},
    "wizard_title": {"en": "Vixen OS v2 Setup", "ar": "تجهيز Vixen OS v2"},
    "step_lang": {"en": "Language", "ar": "اللغة"},
    "step_account": {"en": "Account", "ar": "الحساب"},
    "step_vault": {"en": "Vault", "ar": "الخزنة"},
    "step_ai": {"en": "Vixen AI", "ar": "ذكاء Vixen"},
    "step_apply": {"en": "Finish", "ar": "تطبيق"},
    "welcome_heading": {"en": "Welcome to Vixen OS v2.0", "ar": "أهلين فيك بـ Vixen OS v2.0"},
    "choose_lang": {"en": "Choose your language", "ar": "اختار لغة النظام"},
    "btn_next": {"en": "Next", "ar": "التالي"},
    "btn_back": {"en": "Back", "ar": "رجوع"},
    "btn_apply": {"en": "Apply", "ar": "طبّق"},
    "btn_finish": {"en": "Start Setup", "ar": "ابدأ التجهيز"},
    "btn_close": {"en": "Close", "ar": "إغلاق"},
    "btn_cancel": {"en": "Cancel", "ar": "إلغاء"},
    "btn_approve": {"en": "Approve", "ar": "موافق"},
    "btn_stop": {"en": "Stop", "ar": "إيقاف"},
    "btn_rollback": {"en": "Rollback", "ar": "تراجع"},
    "btn_unlock": {"en": "Unlock Vault", "ar": "افتح الخزنة"},
    "btn_lock": {"en": "Lock Vault", "ar": "اقفل الخزنة"},
    "btn_new_snapshot": {"en": "New Snapshot", "ar": "لقطة جديدة"},
    "btn_diagnose": {"en": "Diagnose & Fix with Gemini", "ar": "افحص وصلّح مع Gemini"},
    "btn_check_update": {"en": "Check Updates", "ar": "فحص التحديثات"},
    "btn_apply_update": {"en": "Check & Update Vixen OS", "ar": "فحص وتحديث Vixen OS"},
    "account_heading": {"en": "Create your account", "ar": "اعمل حسابك"},
    "username": {"en": "Username (lowercase English)", "ar": "اسم المستخدم (أحرف إنكليزي صغيرة)"},
    "password": {"en": "Password (6+ chars)", "ar": "كلمة السر (6 أحرف أو أكتر)"},
    "password_repeat": {"en": "Repeat password", "ar": "كرر كلمة السر"},
    "timezone": {"en": "Time zone", "ar": "المنطقة الزمنية"},
    "vault_heading": {"en": "Encrypted Vault (LUKS2)", "ar": "الخزنة المشفّرة (LUKS2)"},
    "vault_desc": {
        "en": "Protect your files and AI tokens in a separate encrypted partition on this drive.",
        "ar": "احمي ملفاتك ومفاتيح الـ AI بقسم مشفّر مستقل عالفلاشة، حتى لو ضاعت بتضل محمية.",
    },
    "vault_enable": {"en": "Create encrypted vault (recommended)", "ar": "اعمل خزنة مشفّرة (مقترح)"},
    "vault_pass": {"en": "Vault passphrase (8+ chars)", "ar": "كلمة سر الخزنة (8 أحرف أو أكتر)"},
    "ai_heading": {"en": "Connect Vixen AI (Gemini)", "ar": "اربط ذكاء Vixen (Gemini)"},
    "ai_desc": {
        "en": "Choose a free Google Account login (gemini-cli) or a free Gemini API key.",
        "ar": "اختار دخول بحساب Google المجاني أو مفتاح Gemini API مجاني، أو تخطّى للوضع بدون نت.",
    },
    "ai_provider_oauth": {"en": "Google Account (OAuth via gemini-cli)", "ar": "حساب Google (OAuth عبر gemini-cli)"},
    "ai_provider_api": {"en": "Free Gemini API Key (AI Studio)", "ar": "مفتاح Gemini API مجاني"},
    "ai_provider_offline": {"en": "Skip / Offline mode for now", "ar": "تخطّى / بدون نت حالياً"},
    "ai_key_label": {"en": "Gemini API Key", "ar": "مفتاح Gemini API"},
    "mode_full_auto": {"en": "Full-Auto", "ar": "تحكم كامل"},
    "mode_guarded": {"en": "Guarded", "ar": "محمي"},
    "mode_read_only": {"en": "Read-Only", "ar": "قراءة فقط"},
    "nav_overview": {"en": "Overview & Drive Health", "ar": "نظرة عامة وصحة الفلاشة"},
    "nav_ai": {"en": "Vixen AI & Gemini", "ar": "ذكاء Vixen و Gemini"},
    "nav_vault": {"en": "Vault & Privacy", "ar": "الخزنة والخصوصية"},
    "nav_snapshots": {"en": "Snapshots & Rollback", "ar": "اللقطات والتراجع"},
    "nav_doctor": {"en": "Hardware Doctor", "ar": "طبيب العتاد"},
    "nav_store": {"en": "Store & Kits", "ar": "المتجر والباقات"},
    "nav_display": {"en": "Language & Display", "ar": "اللغة والشاشة"},
    "privacy_on": {"en": "Enable Privacy Mode", "ar": "شغّل وضع الخصوصية"},
    "privacy_off": {"en": "Disable Privacy Mode", "ar": "طفّي وضع الخصوصية"},
    "drive_healthy": {"en": "Drive status: Healthy", "ar": "حالة الفلاشة: سليمة"},
    "drive_warning": {"en": "Drive status: Warning detected", "ar": "حالة الفلاشة: انتبه، في تحذير"},
    "drive_critical": {"en": "Drive status: CRITICAL I/O errors!", "ar": "حالة الفلاشة: خطر أخطاء كتابة/قراءة!"},
}


def detect_lang(env: Optional[Dict[str, str]] = None) -> str:
    """Return 'ar' when LANG/LC_ALL starts with 'ar', otherwise 'en'."""
    src = env if env is not None else os.environ
    val = (src.get("LC_ALL") or src.get("LANG") or "").lower()
    return "ar" if val.startswith("ar") else "en"


def is_rtl(lang: str) -> bool:
    return lang.lower().startswith("ar")


def tr(key: str, lang: Optional[str] = None, **fmt: object) -> str:
    """Translate `key` into Levantine Shami ('ar') or English ('en')."""
    selected = (lang or detect_lang()).lower()
    selected = "ar" if selected.startswith("ar") else "en"
    entry = MESSAGES.get(key)
    if not entry:
        return key
    text = entry.get(selected) or entry.get("en") or key
    return text.format(**fmt) if fmt else text
