-- Seed data, run after schema.sql on every startup (in-memory H2).
-- MERGE makes re-runs within the same JVM idempotent.

-- Default manager: username 'admin', password 'admin123' (BCrypt hashed).
-- No explicit id — let IDENTITY assign it so API-inserted users never collide.
MERGE INTO users (username, name, password_hash, user_type, language_code) KEY (username) VALUES
    ('admin', 'Manager', '$2b$10$.cgEOnMR8ko9v5KB6hxlQe7SNgNH2Ej7X7jA9i8sDSmccm5MckSES', 'MANAGER', 'en-IN');

-- Categories (mirrors the mobile app's defaults).
MERGE INTO categories (category_key, label, priority, is_safety_critical) KEY (category_key) VALUES
    ('safety',     'Safety',         100, TRUE),
    ('health',     'Health',          90, TRUE),
    ('early_exit', 'Early exit',      60, FALSE),
    ('leave',      'Leave',           50, FALSE),
    ('advance',    'Salary advance',  40, FALSE),
    ('other',      'Other',           10, FALSE);

-- Decision-call intro templates ({ticket} is replaced with the request id).
MERGE INTO call_templates (language_code, intro_text) KEY (language_code) VALUES
    ('hi-IN', 'यह आवाज़ की ओर से एक कॉल है। आपके द्वारा दर्ज किए गए अनुरोध संख्या {ticket} पर सुपरवाइज़र ने अपना निर्णय ले लिया है। निर्णय सुनने के लिए 1 दबाएँ।'),
    ('bn-IN', 'এটি আওয়াজ-এর পক্ষ থেকে একটি কল। আপনার জমা দেওয়া অনুরোধ নম্বর {ticket}-এর বিষয়ে সুপারভাইজার তাঁর সিদ্ধান্ত নিয়েছেন। সিদ্ধান্ত শুনতে ১ টিপুন।'),
    ('en-IN', 'This is a call from Aawaaz. The supervisor has made a decision on your request number {ticket}. Press 1 to hear the decision.'),
    ('kn-IN', 'ಇದು ಆವಾಜ್‌ನಿಂದ ಒಂದು ಕರೆ. ನಿಮ್ಮ ವಿನಂತಿ ಸಂಖ್ಯೆ {ticket} ಬಗ್ಗೆ ಮೇಲ್ವಿಚಾರಕರು ತಮ್ಮ ನಿರ್ಧಾರ ತೆಗೆದುಕೊಂಡಿದ್ದಾರೆ. ನಿರ್ಧಾರ ಕೇಳಲು 1 ಒತ್ತಿ.'),
    ('ta-IN', 'இது ஆவாஸ் சார்பில் ஒரு அழைப்பு. உங்கள் கோரிக்கை எண் {ticket} குறித்து மேற்பார்வையாளர் தமது முடிவை எடுத்துள்ளார். முடிவைக் கேட்க 1 ஐ அழுத்தவும்.'),
    ('te-IN', 'ఇది ఆవాజ్ నుండి ఒక కాల్. మీ అభ్యర్థన నంబర్ {ticket} గురించి సూపర్‌వైజర్ తన నిర్ణయం తీసుకున్నారు. నిర్ణయం వినడానికి 1 నొక్కండి.'),
    ('od-IN', 'ଏହା ଆୱାଜ୍ ତରଫରୁ ଏକ କଲ୍। ଆପଣଙ୍କ ଅନୁରୋଧ ନମ୍ବର {ticket} ଉପରେ ସୁପରଭାଇଜର ନିଜ ନିଷ୍ପତ୍ତି ନେଇଛନ୍ତି। ନିଷ୍ପତ୍ତି ଶୁଣିବାକୁ 1 ଦବାନ୍ତୁ।');
