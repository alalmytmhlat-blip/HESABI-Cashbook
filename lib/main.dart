import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await CashDb.open();
  runApp(HesabiApp(db: db));
}

class CashDb {
  CashDb(this.db);
  final Database db;
  static Future<CashDb> open() async {
    final root = await getDatabasesPath();
    final db = await openDatabase(p.join(root, 'hesabi.db'), version: 1,
      onCreate: (d, v) async {
        await d.execute('''CREATE TABLE accounts(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL)''');
        await d.execute('''CREATE TABLE transactions(id INTEGER PRIMARY KEY AUTOINCREMENT, account_id INTEGER NOT NULL, kind TEXT NOT NULL CHECK(kind IN ('receipt','payment')), amount INTEGER NOT NULL CHECK(amount > 0), currency TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', happened_at TEXT NOT NULL, FOREIGN KEY(account_id) REFERENCES accounts(id))''');
      },
    );
    await db.execute('PRAGMA foreign_keys = ON');
    return CashDb(db);
  }
  Future<List<Map<String,Object?>>> accounts() => db.query('accounts', orderBy: 'name COLLATE NOCASE');
  Future<int> addAccount(String name, String note) => db.insert('accounts', {'name':name.trim(),'note':note.trim(),'created_at':DateTime.now().toIso8601String()});
  Future<int> addTransaction(int account, String kind, int amount, String currency, String note) => db.insert('transactions', {'account_id':account,'kind':kind,'amount':amount,'currency':currency,'note':note.trim(),'happened_at':DateTime.now().toIso8601String()});
  Future<List<Map<String,Object?>>> ledger(int id) => db.query('transactions', where:'account_id = ?', whereArgs:[id], orderBy:'happened_at DESC, id DESC');
  Future<Map<String,int>> balance(int id) async {
    final rows = await db.rawQuery('SELECT currency, SUM(CASE WHEN kind = \'receipt\' THEN amount ELSE -amount END) AS total FROM transactions WHERE account_id = ? GROUP BY currency',[id]);
    return {for(final r in rows) r['currency'] as String : (r['total'] as num).toInt()};
  }
}

class HesabiApp extends StatelessWidget {
  const HesabiApp({super.key, required this.db});
  final CashDb db;
  @override Widget build(BuildContext context) => MaterialApp(
    title:'محاسب سوفت', debugShowCheckedModeBanner:false,
    locale:const Locale('ar'),
    supportedLocales:const [Locale('ar'),Locale('en')],
    localizationsDelegates:GlobalMaterialLocalizations.delegates,
    theme:ThemeData(colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xFF005B9E)),useMaterial3:true,fontFamily:'Cairo'),
    home:HomePage(db:db),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key,required this.db});
  final CashDb db;
  @override State<HomePage> createState()=>_HomePageState();
}
class _HomePageState extends State<HomePage> {
  List<Map<String,Object?>> items=[];
  @override void initState(){super.initState(); refresh();}
  Future<void> refresh() async {items=await widget.db.accounts(); if(mounted)setState((){});}
  Future<void> createAccount() async {
    final name=TextEditingController(), note=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('حساب جديد'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:name,decoration:const InputDecoration(labelText:'اسم الحساب')),TextField(controller:note,decoration:const InputDecoration(labelText:'ملاحظات'))]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حفظ'))]));
    if(ok==true && name.text.trim().isNotEmpty){await widget.db.addAccount(name.text,note.text);await refresh();}
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('محاسب سوفت',style:TextStyle(fontWeight:FontWeight.bold)),centerTitle:true),
    floatingActionButton:FloatingActionButton.extended(onPressed:createAccount,icon:const Icon(Icons.person_add_alt_1),label:const Text('حساب جديد')),
    body:items.isEmpty?Center(child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.account_balance_wallet_outlined,size:64,color:Colors.blueGrey),const SizedBox(height:12),const Text('ابدأ بإضافة أول حساب'),const Text('سجّل القبض والصرف وتابع الرصيد بسهولة')])):RefreshIndicator(onRefresh:refresh,child:ListView.builder(padding:const EdgeInsets.all(12),itemCount:items.length,itemBuilder:(c,i){final a=items[i];return Card(child:ListTile(leading:const CircleAvatar(child:Icon(Icons.person_outline)),title:Text(a['name'] as String,style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text((a['note'] as String).isEmpty?'كشف الحساب والحركات':'${a['note']}'),trailing:const Icon(Icons.chevron_left),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>AccountPage(db:widget.db,account:a))).then((_)=>refresh())));})),
  );
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key,required this.db,required this.account});
  final CashDb db; final Map<String,Object?> account;
  @override State<AccountPage> createState()=>_AccountPageState();
}
class _AccountPageState extends State<AccountPage>{
  List<Map<String,Object?>> rows=[]; Map<String,int> balances={};
  @override void initState(){super.initState();load();}
  Future<void> load()async{final id=widget.account['id'] as int;rows=await widget.db.ledger(id);balances=await widget.db.balance(id);if(mounted)setState((){});}
  Future<void> add(String kind)async{
    final amount=TextEditingController(),note=TextEditingController();String currency='YER';
    final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,update)=>AlertDialog(title:Text(kind=='receipt'?'تسجيل قبض':'تسجيل صرف'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'المبلغ')),DropdownButtonFormField<String>(value:currency,decoration:const InputDecoration(labelText:'العملة'),items:const [DropdownMenuItem(value:'YER',child:Text('ريال يمني')),DropdownMenuItem(value:'SAR',child:Text('ريال سعودي')),DropdownMenuItem(value:'USD',child:Text('دولار أمريكي'))],onChanged:(v)=>update(()=>currency=v??'YER')),TextField(controller:note,decoration:const InputDecoration(labelText:'البيان'))]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حفظ'))])));
    final n=int.tryParse(amount.text.replaceAll(',','').trim());
    if(ok==true && n!=null && n>0){await widget.db.addTransaction(widget.account['id'] as int,kind,n,currency,note.text);await load();}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.account['name'] as String)),floatingActionButton:FloatingActionButton(onPressed:()=>showModalBottomSheet(context:context,builder:(c)=>SafeArea(child:Wrap(children:[ListTile(leading:const Icon(Icons.call_received,color:Colors.green),title:const Text('تسجيل قبض'),onTap:(){Navigator.pop(c);add('receipt');}),ListTile(leading:const Icon(Icons.call_made,color:Colors.red),title:const Text('تسجيل صرف'),onTap:(){Navigator.pop(c);add('payment');})]))),child:const Icon(Icons.add)),body:Column(children:[if(balances.isNotEmpty)Card(margin:const EdgeInsets.all(12),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('الرصيد حسب العملة',style:TextStyle(fontWeight:FontWeight.bold)),...balances.entries.map((e)=>Text('${e.value} ${e.key}',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w600)))]))),Expanded(child:rows.isEmpty?const Center(child:Text('لا توجد حركات حتى الآن')):ListView.builder(itemCount:rows.length,itemBuilder:(c,i){final r=rows[i];final receipt=r['kind']=='receipt';final date=DateFormat('yyyy/MM/dd - HH:mm').format(DateTime.parse(r['happened_at'] as String));return ListTile(leading:Icon(receipt?Icons.call_received:Icons.call_made,color:receipt?Colors.green:Colors.red),title:Text('${receipt?'قبض':'صرف'} • ${r['amount']} ${r['currency']}'),subtitle:Text('${r['note']}\n$date'),isThreeLine:true);} ))]));
}
