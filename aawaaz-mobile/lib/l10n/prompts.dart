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
  };

  static Prompts forLanguage(String code) =>
      _byLanguage[code] ?? _byLanguage['en-IN']!;
}
