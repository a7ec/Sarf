# رفع صرفياتي الى TestFlight من ويندوز

النسخة مجهزة للاختبار الداخلي. ارفع محتويات المجلد بعد فك الضغط الى جذر مستودع GitHub خاص. تاكد ان مجلد .github ظاهر في الجذر ويا Sarf.xcodeproj. ما فيه رفع تلقائي عند كل تعديل.

## فحص اولي بدون مفاتيح

من Actions اختار Sarf TestFlight ثم Run workflow. خل خيار الرفع بدون علامة. بيشتغل فحص التقويم والتخزين وبناء نسخة ايفون بدون توقيع. فحص Sarf iOS check المنفصل يجرب بناء المحاكي.

## اعداد ابل لمرة وحدة

1. سجل Bundle ID خاص بصرفياتي في [حساب المطور](https://developer.apple.com/account/resources/identifiers/list). استخدم معرف فريد من حسابك، واحرص على فصله عن تطبيقاتك الثانية.
2. من [App Store Connect](https://appstoreconnect.apple.com/apps) اختار اضافة تطبيق iOS واختار نفس المعرف. استخدم الاسم المتاح واللغة العربية وSKU فريد.
3. جهز [ملف توزيع App Store Connect](https://developer.apple.com/account/resources/profiles/list) خاص بالمعرف وبشهادة Apple Distribution اللي عندك مفتاحها الخاص. اذا عندك شهادة توزيع للفريق تقدر تستخدمها اذا كانت سارية، وملف التوزيع لازم يطابق التطبيق اليديد.
4. استخدم مفتاح فريق App Store Connect API بصلاحيات تنزيل ملف التوزيع ورفع نسخة الاختبار. ملف الشهادة p12 لازم يحتوي الشهادة والمفتاح الخاص. لا تحط الملفات او كلمات المرور في المحادثة او الكود او التعليقات.

## ربط المستودع

في Settings افتح Environments وانشئ بيئة testflight. حدد الفرع الافتراضي للنشر وخل التغييرات اللي تشغلها من مصدر موثوق. اضف القيم التالية في هالبيئة. اذا كانت موجودة على مستوى المستودع تقدر تستخدمها بدون تكرارها.

| Variables | القيمة |
| --- | --- |
| APPLE_TEAM_ID | معرف فريق المطور من عشر خانات |
| SARF_BUNDLE_ID | معرف تطبيق صرفياتي في ابل |
| SARF_PROFILE_NAME | اسم ملف التوزيع مثل ما يظهر في حساب المطور بدون امتداد |
| APPSTORE_ISSUER_ID | Issuer ID لفريق App Store Connect |
| APPSTORE_API_KEY_ID | Key ID لمفتاح الفريق |

| Secrets | القيمة |
| --- | --- |
| APPSTORE_API_PRIVATE_KEY | محتوى ملف p8 بالنص الكامل مع سطور البداية والنهاية |
| APPSTORE_CERTIFICATES_FILE_BASE64 | ملف شهادة التوزيع p12 بترميز Base64 |
| APPSTORE_CERTIFICATES_PASSWORD | كلمة مرور ملف p12 |

## الرفع

من Actions اختار Sarf TestFlight ثم Run workflow على الفرع الافتراضي. حط علامة على Upload the signed build وشغل المسار. عقب نجاح الفحص، يوقع المشروع ويصدر نسخة داخلية ويرفعها. تستخدم بيئة GitHub المستضافة على macOS وقد تستهلك من رصيد الدقائق عندك.

راجع [App Store Connect](https://appstoreconnect.apple.com/apps) ثم صرفياتي ثم TestFlight. نجاح خطوة الرفع يعني ان الملف انرسل لابل. تريا لين تخلص المعالجة وراجع اي طلب معلومات او امتثال يظهر لك. اختار مجموعة الاختبار الداخلي واضف النسخة وحسابك اذا احتجت. اذا عندك مجموعة داخلية مفعّل فيها التوزيع التلقائي، راجع اعضاءها قبل الرفع. المسار ما يضيف مختبرين ولا يقدم التطبيق للنشر العام.

[دليل ابل لرفع النسخ](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/) · [الاختبار الداخلي](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/) · [مثال اجراءات البناء](https://github.com/Apple-Actions/Example-iOS)
