# رفع صرفياتي الى TestFlight

المعرف المسجل هو dev.a7med.sarf. المشروع مخصص للايفون والتوقيع السحابي عبر Xcode. المسار يرفع نسخة للاختبار الداخلي فقط. ما يضيف مختبرين ولا يقدم التطبيق للنشر العام.

## فحص بدون توقيع

شغل Sarf iOS check من Actions لفحص المحاكي والارشيف ووجود اجراء سجل صرفية. تقدر تختار Sarf TestFlight من الفرع الرئيسي بدون تفعيل الرفع اذا تبا تختبر تجهيز الارشيف فقط.

## الخطوة الباقية عند صاحب الحساب

من [مفاتيح الفريق](https://appstoreconnect.apple.com/access/integrations/api) اختار Download عند Sarf CI، واحفظ الملف بمكان آمن. ابل تسمح بتنزيله مرة وحدة. افتح [اضافة سر لمستودع صرفياتي](https://github.com/a7ec/Sarf/settings/secrets/actions/new) وسمّه APPSTORE_API_PRIVATE_KEY. افتح الملف بمحرر نصوص محلي وانسخ نصه كامل لخانة Secret واحفظه. لا ترفع الملف للكود او ترسله في المحادثة. المفتاح منفصل بدور App Manager وصلاحياته تشمل تطبيقات الفريق.

## اعداد التوقيع

تاكد ان سجل صرفياتي في App Store Connect يستخدم المعرف المسجل. استخدم مفتاح فريق App Store Connect API مصرح له بالتوقيع السحابي ورفع التطبيق، في بيئة testflight او اعدادات Actions الخاصة بالمستودع. خل الوصول مقتصر على الفرع الرئيسي الموثوق.

| النوع | الاسم | المحتوى |
| --- | --- | --- |
| Variable | APPSTORE_ISSUER_ID | اختياري، معرف الجهة المصدرة مضبوط مسبقا لفريق صرفياتي |
| Variable | APPSTORE_API_KEY_ID | اختياري، معرف Sarf CI مضبوط مسبقا |
| Secret | APPSTORE_API_PRIVATE_KEY | نص ملف p8 كامل مع سطور البداية والنهاية |

لا ترفع المفتاح كملف عادي ولا ترسله بالمحادثة. في هالمسار ابل تدير شهادة التوزيع، وما يحتاج ترفع ملف p12 او ملف توزيع يدوي. المفتاح المؤقت ينحذف عقب خطوة التوقيع. اذا قررت تحذف السر من GitHub عقب الرفع، بتحتاج تضيفه مرة ثانية للنسخة الياية.

## الرفع

على الفرع الرئيسي من [Sarf TestFlight](https://github.com/a7ec/Sarf/actions/workflows/testflight.yml) اختر Run workflow وفعّل خيار الرفع. بعد الرفع تريا المعالجة من [App Store Connect](https://appstoreconnect.apple.com/apps) ثم صرفياتي ثم TestFlight. راجع اي متطلبات امتثال تظهر لك. ضيف النسخة لمجموعة الاختبار الداخلي اذا احتجت، وتاكد من اعضاء اي مجموعة عندها توزيع تلقائي قبل الرفع.

[التوقيع السحابي من ابل](https://developer.apple.com/videos/play/wwdc2021/10204/) · [الاختبار الداخلي](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)
