import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() => runApp(const WiFiShadowApp());

class WiFiShadowApp extends StatelessWidget {
  const WiFiShadowApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'WiFi Shadow 2.0',
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: const Color(0xff10151d),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff00d4a6), brightness: Brightness.dark),
      cardTheme: const CardThemeData(color: Color(0xff1a2430)),
    ),
    home: const Dashboard(),
  );
}

class Voucher {
  final String name, password, profile;
  const Voucher(this.name, this.password, this.profile);
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final host = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  final profile = TextEditingController(text: 'default');
  final count = TextEditingController(text: '10');
  final proxy = TextEditingController(text: 'http://localhost:8787');
  final proxyToken = TextEditingController();
  bool useProxy = false, busy = false, obscure = true;
  String status = 'غير متصل';
  List<Voucher> vouchers = [];
  List<String> logs = [];

  void log(String s) => setState(() { logs.insert(0, '${DateTime.now().toLocal().toString().substring(0,19)}  $s'); });
  String randomCode(int length) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
  }
  List<Voucher> generate(int n) => List.generate(n, (i) {
    final code = randomCode(8);
    return Voucher('WS-$code', code, profile.text.trim().isEmpty ? 'default' : profile.text.trim());
  });

  Uri endpoint(String path) {
    final base = useProxy ? proxy.text.trim() : host.text.trim();
    final normalized = base.startsWith('http') ? base : 'https://$base';
    return Uri.parse('${normalized.replaceFirst(RegExp(r'/+$'), '')}$path');
  }

  Future<Map<String,String>> headers() async {
    if (useProxy) return {'Content-Type':'application/json','x-ws-token':proxyToken.text.trim()};
    final token = base64Encode(utf8.encode('${username.text}:${password.text}'));
    return {'Authorization':'Basic $token','Content-Type':'application/json'};
  }

  Future<void> connect() async {
    if (host.text.trim().isEmpty && !useProxy) { show('أدخل عنوان الراوتر'); return; }
    setState(() { busy=true; status='جارٍ الاتصال...'; });
    try {
      final uri = useProxy ? endpoint('/health') : endpoint('/rest/system/resource');
      final response = await http.get(uri, headers: await headers()).timeout(const Duration(seconds: 12));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        setState(() => status='متصل - HTTP ${response.statusCode}');
        log('نجح الاتصال بواجهة الإدارة');
      } else {
        setState(() => status='فشل الاتصال - HTTP ${response.statusCode}');
        log('رفض الراوتر الطلب: HTTP ${response.statusCode}');
      }
    } catch (e) {
      setState(() => status='تعذر الاتصال');
      log('خطأ اتصال: $e');
    } finally { if(mounted) setState(()=>busy=false); }
  }

  Future<void> createVouchers() async {
    if (vouchers.isEmpty) { show('أنشئ مجموعة بطاقات أولاً'); return; }
    if (!useProxy && (host.text.isEmpty || username.text.isEmpty || password.text.isEmpty)) {
      show('أدخل بيانات اتصال MikroTik'); return;
    }
    setState(()=>busy=true);
    int ok=0;
    for (final v in vouchers) {
      try {
        final uri = useProxy ? endpoint('/api/vouchers') : endpoint('/rest/ip/hotspot/user');
        final body = {'name':v.name,'password':v.password,'profile':v.profile,'comment':'Created by WiFi Shadow 2.0'};
        final response = await http.put(uri, headers: await headers(), body: jsonEncode(body)).timeout(const Duration(seconds:10));
        if (response.statusCode >= 200 && response.statusCode < 300) ok++;
        else log('لم تنشأ ${v.name}: HTTP ${response.statusCode}');
      } catch(e) { log('خطأ ${v.name}: $e'); }
    }
    log('اكتمل إنشاء $ok من ${vouchers.length} بطاقة');
    if(mounted) { setState(()=>busy=false); show('تم إنشاء $ok من ${vouchers.length} بطاقة'); }
  }

  Future<void> loadUsers() async {
    setState(()=>busy=true);
    try {
      final uri = useProxy ? endpoint('/api/vouchers') : endpoint('/rest/ip/hotspot/user');
      final r = await http.get(uri,headers: await headers()).timeout(const Duration(seconds:12));
      if(r.statusCode==200) {
        final data=jsonDecode(r.body);
        final list=data is List ? data : (data['data'] as List? ?? []);
        setState(()=>vouchers=list.map((x)=>Voucher('${x['name']??''}','${x['password']??''}','${x['profile']??'default'}')).toList());
        log('تم جلب ${vouchers.length} حساب Hotspot');
      } else { log('تعذر جلب الحسابات: HTTP ${r.statusCode}'); }
    } catch(e) { log('خطأ قراءة الحسابات: $e'); }
    finally { if(mounted) setState(()=>busy=false); }
  }

  void show(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));
  @override
  void dispose() {
    host.dispose(); username.dispose(); password.dispose(); profile.dispose(); count.dispose(); proxy.dispose(); proxyToken.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('WiFi Shadow 2.0'), actions:[IconButton(onPressed:()=>show('إدارة آمنة لشبكتك فقط'),icon:const Icon(Icons.info_outline))]),
    body: ListView(padding: const EdgeInsets.all(16), children:[
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('اتصال MikroTik',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
        const SizedBox(height:10),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('الاتصال عبر وسيط Web API'),subtitle:const Text('فعّله للوحة الويب؛ لا تضع بيانات الراوتر في المتصفح'),value:useProxy,onChanged:(v)=>setState(()=>useProxy=v)),
        if(useProxy) ...[field(proxy,'عنوان الوسيط (Proxy URL)'),field(proxyToken,'رمز حماية الوسيط (WS_PROXY_TOKEN)',secret:true)] else ...[
          field(host,'عنوان الراوتر أو DNS (مثال: https://192.168.88.1)'),
          field(username,'اسم مستخدم RouterOS'),
          field(password,'كلمة مرور RouterOS',secret:true),
        ],
        Row(children:[Expanded(child:Text(status)),FilledButton(onPressed:busy?null:connect,child:const Text('اتصال'))])
      ]))),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('مولّد بطاقات Hotspot',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
        const SizedBox(height:10),
        field(profile,'Hotspot User Profile'),
        field(count,'عدد البطاقات (1–500)',numeric:true),
        Row(children:[
          Expanded(child:OutlinedButton.icon(onPressed:busy?null:(){
            final n=int.tryParse(count.text)??0;
            if(n<1||n>500){show('العدد يجب أن يكون بين 1 و500');return;}
            setState(()=>vouchers=generate(n)); log('تم توليد $n بطاقة محلياً');
          },icon:const Icon(Icons.auto_awesome),label:const Text('توليد أكواد'))),
          const SizedBox(width:8),
          Expanded(child:FilledButton.icon(onPressed:busy?null:createVouchers,icon:const Icon(Icons.cloud_upload),label:const Text('رفع للراوتر'))),
        ]),
        OutlinedButton.icon(onPressed:busy?null:loadUsers,icon:const Icon(Icons.refresh),label:const Text('قراءة حسابات الراوتر')),
      ]))),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[const Expanded(child:Text('البطاقات',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold))),Text('${vouchers.length}')]),
        if(vouchers.isEmpty) const Padding(padding:EdgeInsets.all(14),child:Text('لا توجد بطاقات معروضة حالياً')),
        ...vouchers.take(100).map((v)=>ListTile(dense:true,leading:const Icon(Icons.confirmation_number_outlined),title:Text(v.name),subtitle:Text('الرمز: ${v.password}  •  Profile: ${v.profile}'))),
        if(vouchers.length>100) Text('يتم عرض أول 100 بطاقة من أصل ${vouchers.length}')
      ]))),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('سجل العمليات',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
        if(logs.isEmpty) const Text('لا توجد عمليات مسجلة'),
        ...logs.take(30).map((x)=>Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Text(x,style:const TextStyle(fontSize:12,color:Colors.white70))))
      ]))),
      const Padding(padding:EdgeInsets.all(12),child:Text('تنبيه: استخدم الأداة على راوتر تملكه أو لديك تصريح بإدارته. لا تحفظ بيانات الدخول داخل التطبيق أو تشاركها.',textAlign:TextAlign.center,style:TextStyle(color:Colors.orangeAccent))),
    ]),
  );

  Widget field(TextEditingController c,String label,{bool secret=false,bool numeric=false})=>Padding(
    padding:const EdgeInsets.symmetric(vertical:5),
    child:TextField(controller:c, obscureText:secret&&obscure, keyboardType:numeric?TextInputType.number:TextInputType.text,
      decoration:InputDecoration(labelText:label,border:const OutlineInputBorder(),suffixIcon:secret?IconButton(icon:Icon(obscure?Icons.visibility:Icons.visibility_off),onPressed:()=>setState(()=>obscure=!obscure)):null)),
  );
}
