/// Spoken + on-screen prompt strings per supported language (hi/bn/en).
class Prompts {
  final String ask; // "Tell me what you need"
  final String confirmPrefix; // "You said:"
  final String confirmSuffix; // "Is that correct?"
  final String yes;
  final String no;
  final String ackPrefix; // spoken before the ticket number
  final String retry; // "Let's try again"
  final String noInput; // "I didn't catch that"
  final String tapToSpeak;
  final String pending; // "Your request is still pending"
  final String ticketPrompt; // "Please tell me your ticket number"
  final String ticketRetry; // re-asked when the number wasn't caught
  final String listening; // on-screen 'Listening…' label
  final String registerWithManager; // spoken when a face isn't recognised (kiosk)
  final String noSuchTicket; // spoken when a ticket number isn't found
  final String clarify; // re-prompt when the intent is unclear (kiosk)
  final String closing; // spoken as the kiosk finishes with a worker
  final String reassureTicket; // "you don't need to remember the number"
  final String noRequests; // spoken when the worker has no requests on file
  final String myRequestsTitle; // on-screen heading for the worker's list
  final String oneRequest; // spoken summary when the worker has exactly one
  final String manyRequestsTpl; // spoken summary for >1 ({n}/{r}/{p} placeholders)

  const Prompts({
    required this.ask,
    required this.confirmPrefix,
    required this.confirmSuffix,
    required this.yes,
    required this.no,
    required this.ackPrefix,
    required this.retry,
    required this.noInput,
    required this.tapToSpeak,
    required this.pending,
    required this.ticketPrompt,
    required this.ticketRetry,
    required this.listening,
    required this.registerWithManager,
    required this.noSuchTicket,
    required this.clarify,
    required this.closing,
    required this.reassureTicket,
    required this.noRequests,
    required this.myRequestsTitle,
    required this.oneRequest,
    required this.manyRequestsTpl,
  });

  String confirm(String transcript) => '$confirmPrefix "$transcript". $confirmSuffix';
  String acknowledge(int ticketNo) => '$ackPrefix $ticketNo.';

  /// What to read aloud for a query's status: the manager's reply, else pending.
  String statusSpeech(String? managerComment) =>
      (managerComment != null && managerComment.trim().isNotEmpty)
          ? managerComment
          : pending;

  /// The full spoken status for a worker identified by face: a short count
  /// summary followed by their most recent request (their own words) and its
  /// outcome (manager's reply, else "pending").
  String myStatus({
    required int total,
    required int resolved,
    required String latestText,
    String? latestReply,
  }) {
    final head = total <= 1
        ? oneRequest
        : manyRequestsTpl
            .replaceAll('{n}', '$total')
            .replaceAll('{r}', '$resolved')
            .replaceAll('{p}', '${total - resolved}');
    return '$head "$latestText". ${statusSpeech(latestReply)}';
  }

  static const Map<String, Prompts> _byLanguage = {
    'en-IN': Prompts(
      ask: 'Please tell me what you need.',
      confirmPrefix: 'You said:',
      confirmSuffix: 'Is that correct?',
      yes: 'Yes',
      no: 'No',
      ackPrefix: 'Thank you. Your request is filed. Your ticket number is',
      retry: "Okay, let's try again.",
      noInput: "I didn't catch that. Please tap the microphone and speak.",
      tapToSpeak: 'Tap to speak',
      pending: 'Your request is still pending.',
      ticketPrompt: 'Please tell me your ticket number.',
      ticketRetry:
          "Sorry, I didn't catch the number. Please say your ticket number again.",
      listening: 'Listening…',
      registerWithManager:
          'Sorry, I could not recognise you. Please ask your manager to register you.',
      noSuchTicket: 'I could not find a request with that number.',
      clarify:
          'Would you like to raise a new request, or check an existing one?',
      closing: 'Have a good day.',
      reassureTicket:
          'You do not need to remember this number. Just come back and ask me for your status.',
      noRequests:
          'You have not raised any request yet. Please tell me what you need.',
      myRequestsTitle: 'Your requests',
      oneRequest: 'You have one request.',
      manyRequestsTpl:
          'You have {n} requests: {r} resolved and {p} pending. Your most recent one:',
    ),
    'hi-IN': Prompts(
      ask: 'कृपया बताइए आपको क्या चाहिए।',
      confirmPrefix: 'आपने कहा:',
      confirmSuffix: 'क्या यह सही है?',
      yes: 'हाँ',
      no: 'नहीं',
      ackPrefix: 'धन्यवाद। आपका अनुरोध दर्ज कर लिया गया है। आपका टिकट नंबर है',
      retry: 'ठीक है, फिर से कोशिश करते हैं।',
      noInput: 'मुझे सुनाई नहीं दिया। कृपया माइक दबाकर बोलिए।',
      tapToSpeak: 'बोलने के लिए दबाएँ',
      pending: 'आपका अनुरोध अभी लंबित है।',
      ticketPrompt: 'कृपया अपना टिकट नंबर बताइए।',
      ticketRetry:
          'माफ़ कीजिए, मुझे नंबर समझ नहीं आया। कृपया अपना टिकट नंबर फिर से बताइए।',
      listening: 'सुन रहा हूँ…',
      registerWithManager:
          'माफ़ कीजिए, मैं आपको पहचान नहीं पाया। कृपया अपने प्रबंधक से पंजीकरण करवाएँ।',
      noSuchTicket: 'मुझे उस नंबर से कोई अनुरोध नहीं मिला।',
      clarify:
          'क्या आप नया अनुरोध दर्ज करना चाहते हैं, या किसी अनुरोध की स्थिति जाननी है?',
      closing: 'आपका दिन शुभ हो।',
      reassureTicket:
          'आपको यह नंबर याद रखने की ज़रूरत नहीं है। बस वापस आकर मुझसे अपनी स्थिति पूछिए।',
      noRequests:
          'आपने अभी तक कोई अनुरोध दर्ज नहीं किया है। कृपया बताइए आपको क्या चाहिए।',
      myRequestsTitle: 'आपके अनुरोध',
      oneRequest: 'आपका एक अनुरोध है।',
      manyRequestsTpl:
          'आपके {n} अनुरोध हैं: {r} पूरे हो चुके हैं और {p} लंबित हैं। आपका सबसे नया अनुरोध:',
    ),
    'bn-IN': Prompts(
      ask: 'অনুগ্রহ করে বলুন আপনার কী প্রয়োজন।',
      confirmPrefix: 'আপনি বলেছেন:',
      confirmSuffix: 'এটা কি ঠিক আছে?',
      yes: 'হ্যাঁ',
      no: 'না',
      ackPrefix: 'ধন্যবাদ। আপনার অনুরোধ জমা হয়েছে। আপনার টিকিট নম্বর',
      retry: 'ঠিক আছে, আবার চেষ্টা করি।',
      noInput: 'আমি শুনতে পাইনি। অনুগ্রহ করে মাইকে চাপ দিয়ে বলুন।',
      tapToSpeak: 'বলতে চাপ দিন',
      pending: 'আপনার অনুরোধ এখনও মুলতুবি রয়েছে।',
      ticketPrompt: 'অনুগ্রহ করে আপনার টিকিট নম্বর বলুন।',
      ticketRetry:
          'দুঃখিত, আমি নম্বরটি বুঝতে পারিনি। অনুগ্রহ করে আপনার টিকিট নম্বর আবার বলুন।',
      listening: 'শুনছি…',
      registerWithManager:
          'দুঃখিত, আমি আপনাকে চিনতে পারিনি। অনুগ্রহ করে আপনার ম্যানেজারকে দিয়ে নিবন্ধন করান।',
      noSuchTicket: 'আমি সেই নম্বরের কোনো অনুরোধ খুঁজে পাইনি।',
      clarify:
          'আপনি কি নতুন অনুরোধ জানাতে চান, নাকি কোনো অনুরোধের অবস্থা জানতে চান?',
      closing: 'আপনার দিন শুভ হোক।',
      reassureTicket:
          'আপনাকে এই নম্বরটি মনে রাখতে হবে না। শুধু ফিরে এসে আমাকে আপনার অবস্থা জিজ্ঞাসা করুন।',
      noRequests:
          'আপনি এখনও কোনো অনুরোধ জানাননি। অনুগ্রহ করে বলুন আপনার কী প্রয়োজন।',
      myRequestsTitle: 'আপনার অনুরোধ',
      oneRequest: 'আপনার একটি অনুরোধ আছে।',
      manyRequestsTpl:
          'আপনার {n} টি অনুরোধ আছে: {r} টি সমাধান হয়েছে এবং {p} টি মুলতুবি আছে। আপনার সবচেয়ে সাম্প্রতিক অনুরোধ:',
    ),
    'kn-IN': Prompts(
      ask: 'ದಯವಿಟ್ಟು ನಿಮಗೆ ಏನು ಬೇಕು ಎಂದು ಹೇಳಿ.',
      confirmPrefix: 'ನೀವು ಹೇಳಿದ್ದು:',
      confirmSuffix: 'ಇದು ಸರಿಯೇ?',
      yes: 'ಹೌದು',
      no: 'ಇಲ್ಲ',
      ackPrefix: 'ಧನ್ಯವಾದಗಳು. ನಿಮ್ಮ ವಿನಂತಿ ದಾಖಲಾಗಿದೆ. ನಿಮ್ಮ ಟಿಕೆಟ್ ಸಂಖ್ಯೆ',
      retry: 'ಸರಿ, ಇನ್ನೊಮ್ಮೆ ಪ್ರಯತ್ನಿಸೋಣ.',
      noInput: 'ನನಗೆ ಕೇಳಿಸಲಿಲ್ಲ. ದಯವಿಟ್ಟು ಮೈಕ್ ಒತ್ತಿ ಮಾತನಾಡಿ.',
      tapToSpeak: 'ಮಾತನಾಡಲು ಒತ್ತಿ',
      pending: 'ನಿಮ್ಮ ವಿನಂತಿ ಇನ್ನೂ ಬಾಕಿ ಇದೆ.',
      ticketPrompt: 'ದಯವಿಟ್ಟು ನಿಮ್ಮ ಟಿಕೆಟ್ ಸಂಖ್ಯೆ ಹೇಳಿ.',
      ticketRetry:
          'ಕ್ಷಮಿಸಿ, ಸಂಖ್ಯೆ ಕೇಳಿಸಲಿಲ್ಲ. ದಯವಿಟ್ಟು ನಿಮ್ಮ ಟಿಕೆಟ್ ಸಂಖ್ಯೆ ಮತ್ತೊಮ್ಮೆ ಹೇಳಿ.',
      listening: 'ಕೇಳುತ್ತಿದ್ದೇನೆ…',
      registerWithManager:
          'ಕ್ಷಮಿಸಿ, ನಾನು ನಿಮ್ಮನ್ನು ಗುರುತಿಸಲಾಗಲಿಲ್ಲ. ದಯವಿಟ್ಟು ನಿಮ್ಮ ಮ್ಯಾನೇಜರ್ ಅವರಿಂದ ನೋಂದಣಿ ಮಾಡಿಸಿ.',
      noSuchTicket: 'ಆ ಸಂಖ್ಯೆಯ ಯಾವುದೇ ವಿನಂತಿ ಸಿಗಲಿಲ್ಲ.',
      clarify:
          'ನೀವು ಹೊಸ ವಿನಂತಿ ಸಲ್ಲಿಸಬೇಕೇ, ಅಥವಾ ಇರುವ ವಿನಂತಿಯ ಸ್ಥಿತಿ ತಿಳಿಯಬೇಕೇ?',
      closing: 'ನಿಮ್ಮ ದಿನ ಶುಭವಾಗಿರಲಿ.',
      reassureTicket:
          'ಈ ಸಂಖ್ಯೆಯನ್ನು ನೆನಪಿಟ್ಟುಕೊಳ್ಳುವ ಅಗತ್ಯವಿಲ್ಲ. ಮತ್ತೆ ಬಂದು ನಿಮ್ಮ ಸ್ಥಿತಿ ಕೇಳಿ.',
      noRequests:
          'ನೀವು ಇನ್ನೂ ಯಾವುದೇ ವಿನಂತಿ ಸಲ್ಲಿಸಿಲ್ಲ. ದಯವಿಟ್ಟು ನಿಮಗೆ ಏನು ಬೇಕು ಎಂದು ಹೇಳಿ.',
      myRequestsTitle: 'ನಿಮ್ಮ ವಿನಂತಿಗಳು',
      oneRequest: 'ನಿಮಗೆ ಒಂದು ವಿನಂತಿ ಇದೆ.',
      manyRequestsTpl:
          'ನಿಮಗೆ {n} ವಿನಂತಿಗಳಿವೆ: {r} ಪರಿಹಾರವಾಗಿವೆ ಮತ್ತು {p} ಬಾಕಿ ಇವೆ. ನಿಮ್ಮ ಇತ್ತೀಚಿನದು:',
    ),
    'ta-IN': Prompts(
      ask: 'உங்களுக்கு என்ன வேண்டும் என்று சொல்லுங்கள்.',
      confirmPrefix: 'நீங்கள் சொன்னது:',
      confirmSuffix: 'இது சரியா?',
      yes: 'ஆம்',
      no: 'இல்லை',
      ackPrefix: 'நன்றி. உங்கள் கோரிக்கை பதிவு செய்யப்பட்டது. உங்கள் டிக்கெட் எண்',
      retry: 'சரி, மீண்டும் முயற்சிப்போம்.',
      noInput: 'எனக்கு கேட்கவில்லை. தயவுசெய்து மைக்கை அழுத்தி பேசுங்கள்.',
      tapToSpeak: 'பேச அழுத்தவும்',
      pending: 'உங்கள் கோரிக்கை இன்னும் நிலுவையில் உள்ளது.',
      ticketPrompt: 'தயவுசெய்து உங்கள் டிக்கெட் எண்ணைச் சொல்லுங்கள்.',
      ticketRetry:
          'மன்னிக்கவும், எண் கேட்கவில்லை. தயவுசெய்து உங்கள் டிக்கெட் எண்ணை மீண்டும் சொல்லுங்கள்.',
      listening: 'கேட்கிறேன்…',
      registerWithManager:
          'மன்னிக்கவும், உங்களை அடையாளம் காண முடியவில்லை. தயவுசெய்து உங்கள் மேலாளரிடம் பதிவு செய்யுங்கள்.',
      noSuchTicket: 'அந்த எண்ணில் எந்தக் கோரிக்கையும் கிடைக்கவில்லை.',
      clarify:
          'நீங்கள் புதிய கோரிக்கையைப் பதிவு செய்ய விரும்புகிறீர்களா, அல்லது இருக்கும் ஒன்றின் நிலையை அறிய விரும்புகிறீர்களா?',
      closing: 'உங்கள் நாள் இனிதாக அமையட்டும்.',
      reassureTicket:
          'இந்த எண்ணை நினைவில் வைக்க வேண்டியதில்லை. மீண்டும் வந்து உங்கள் நிலையைக் கேளுங்கள்.',
      noRequests:
          'நீங்கள் இன்னும் எந்தக் கோரிக்கையும் பதிவு செய்யவில்லை. உங்களுக்கு என்ன வேண்டும் என்று சொல்லுங்கள்.',
      myRequestsTitle: 'உங்கள் கோரிக்கைகள்',
      oneRequest: 'உங்களுக்கு ஒரு கோரிக்கை உள்ளது.',
      manyRequestsTpl:
          'உங்களுக்கு {n} கோரிக்கைகள் உள்ளன: {r} தீர்க்கப்பட்டது, {p} நிலுவையில் உள்ளது. உங்கள் சமீபத்தியது:',
    ),
    'te-IN': Prompts(
      ask: 'దయచేసి మీకు ఏమి కావాలో చెప్పండి.',
      confirmPrefix: 'మీరు చెప్పింది:',
      confirmSuffix: 'ఇది సరైనదేనా?',
      yes: 'అవును',
      no: 'కాదు',
      ackPrefix: 'ధన్యవాదాలు. మీ అభ్యర్థన నమోదైంది. మీ టికెట్ నంబర్',
      retry: 'సరే, మళ్ళీ ప్రయత్నిద్దాం.',
      noInput: 'నాకు వినిపించలేదు. దయచేసి మైక్ నొక్కి మాట్లాడండి.',
      tapToSpeak: 'మాట్లాడటానికి నొక్కండి',
      pending: 'మీ అభ్యర్థన ఇంకా పెండింగ్‌లో ఉంది.',
      ticketPrompt: 'దయచేసి మీ టికెట్ నంబర్ చెప్పండి.',
      ticketRetry:
          'క్షమించండి, నంబర్ వినిపించలేదు. దయచేసి మీ టికెట్ నంబర్ మళ్ళీ చెప్పండి.',
      listening: 'వింటున్నాను…',
      registerWithManager:
          'క్షమించండి, నేను మిమ్మల్ని గుర్తించలేకపోయాను. దయచేసి మీ మేనేజర్‌తో నమోదు చేయించుకోండి.',
      noSuchTicket: 'ఆ నంబర్‌తో ఏ అభ్యర్థనా దొరకలేదు.',
      clarify:
          'మీరు కొత్త అభ్యర్థన నమోదు చేయాలనుకుంటున్నారా, లేదా ఉన్న దాని స్థితి తెలుసుకోవాలనుకుంటున్నారా?',
      closing: 'మీ రోజు శుభంగా ఉండాలి.',
      reassureTicket:
          'ఈ నంబర్‌ను గుర్తుంచుకోవాల్సిన అవసరం లేదు. మళ్ళీ వచ్చి మీ స్థితి అడగండి.',
      noRequests:
          'మీరు ఇంకా ఏ అభ్యర్థనా నమోదు చేయలేదు. దయచేసి మీకు ఏమి కావాలో చెప్పండి.',
      myRequestsTitle: 'మీ అభ్యర్థనలు',
      oneRequest: 'మీకు ఒక అభ్యర్థన ఉంది.',
      manyRequestsTpl:
          'మీకు {n} అభ్యర్థనలు ఉన్నాయి: {r} పరిష్కరించబడ్డాయి, {p} పెండింగ్‌లో ఉన్నాయి. మీ తాజాది:',
    ),
    'od-IN': Prompts(
      ask: 'ଦୟାକରି ଆପଣଙ୍କୁ କଣ ଦରକାର କୁହନ୍ତୁ।',
      confirmPrefix: 'ଆପଣ କହିଲେ:',
      confirmSuffix: 'ଏହା କି ଠିକ୍ ଅଛି?',
      yes: 'ହଁ',
      no: 'ନା',
      ackPrefix: 'ଧନ୍ୟବାଦ। ଆପଣଙ୍କ ଅନୁରୋଧ ଦାଖଲ ହୋଇଛି। ଆପଣଙ୍କ ଟିକେଟ୍ ନମ୍ବର',
      retry: 'ଠିକ୍ ଅଛି, ପୁଣି ଥରେ ଚେଷ୍ଟା କରିବା।',
      noInput: 'ମୋତେ ଶୁଣାଗଲା ନାହିଁ। ଦୟାକରି ମାଇକ୍ ଦବାଇ କୁହନ୍ତୁ।',
      tapToSpeak: 'କହିବାକୁ ଦବାନ୍ତୁ',
      pending: 'ଆପଣଙ୍କ ଅନୁରୋଧ ଏବେ ବି ବିଚାରାଧୀନ ଅଛି।',
      ticketPrompt: 'ଦୟାକରି ଆପଣଙ୍କ ଟିକେଟ୍ ନମ୍ବର କୁହନ୍ତୁ।',
      ticketRetry:
          'କ୍ଷମା କରନ୍ତୁ, ନମ୍ବର ଶୁଣାଗଲା ନାହିଁ। ଦୟାକରି ଆପଣଙ୍କ ଟିକେଟ୍ ନମ୍ବର ପୁଣି କୁହନ୍ତୁ।',
      listening: 'ଶୁଣୁଛି…',
      registerWithManager:
          'କ୍ଷମା କରନ୍ତୁ, ମୁଁ ଆପଣଙ୍କୁ ଚିହ୍ନି ପାରିଲି ନାହିଁ। ଦୟାକରି ଆପଣଙ୍କ ମ୍ୟାନେଜରଙ୍କ ଦ୍ୱାରା ପଞ୍ଜିକରଣ କରନ୍ତୁ।',
      noSuchTicket: 'ସେହି ନମ୍ବରର କୌଣସି ଅନୁରୋଧ ମିଳିଲା ନାହିଁ।',
      clarify:
          'ଆପଣ ନୂଆ ଅନୁରୋଧ ଦାଖଲ କରିବାକୁ ଚାହାଁନ୍ତି, ନା ବିଦ୍ୟମାନ ଅନୁରୋଧର ସ୍ଥିତି ଜାଣିବାକୁ ଚାହାଁନ୍ତି?',
      closing: 'ଆପଣଙ୍କ ଦିନ ଶୁଭ ହେଉ।',
      reassureTicket:
          'ଏହି ନମ୍ବର ମନେ ରଖିବା ଆବଶ୍ୟକ ନାହିଁ। କେବଳ ପୁଣି ଆସି ଆପଣଙ୍କ ସ୍ଥିତି ପଚାରନ୍ତୁ।',
      noRequests:
          'ଆପଣ ଏ ପର୍ଯ୍ୟନ୍ତ କୌଣସି ଅନୁରୋଧ ଦାଖଲ କରିନାହାଁନ୍ତି। ଦୟାକରି ଆପଣଙ୍କୁ କଣ ଦରକାର କୁହନ୍ତୁ।',
      myRequestsTitle: 'ଆପଣଙ୍କ ଅନୁରୋଧ',
      oneRequest: 'ଆପଣଙ୍କର ଗୋଟିଏ ଅନୁରୋଧ ଅଛି।',
      manyRequestsTpl:
          'ଆପଣଙ୍କର {n} ଅନୁରୋଧ ଅଛି: {r} ସମାଧାନ ହୋଇଛି ଏବଂ {p} ବିଚାରାଧୀନ ଅଛି। ଆପଣଙ୍କ ସମ୍ପ୍ରତିକତମ:',
    ),
  };

  static Prompts forLanguage(String code) =>
      _byLanguage[code] ?? _byLanguage['en-IN']!;
}
