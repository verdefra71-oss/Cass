import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';

String dataIt(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String meseIt(DateTime d) {
  const mesi = [
    'GENNAIO',
    'FEBBRAIO',
    'MARZO',
    'APRILE',
    'MAGGIO',
    'GIUGNO',
    'LUGLIO',
    'AGOSTO',
    'SETTEMBRE',
    'OTTOBRE',
    'NOVEMBRE',
    'DICEMBRE',
  ];
  return '${mesi[d.month - 1]} ${d.year}';
}

String euro(double n) => '${n.toStringAsFixed(2).replaceAll('.', ',')} €';

String normalizzaTesto(String value) {
  const sostituzioni = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ä': 'a',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'ö': 'o',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };
  var result = value.trim().toLowerCase();
  sostituzioni.forEach((da, a) => result = result.replaceAll(da, a));
  return result.replaceAll(RegExp(r'\s+'), ' ');
}

String categoriaCanoniche(String value, Iterable<String> esistenti) {
  final pulita = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  final chiave = normalizzaTesto(pulita);
  for (final esistente in esistenti) {
    if (normalizzaTesto(esistente) == chiave) return esistente;
  }
  return pulita;
}

class Movimento {
  final String id;
  final DateTime data;
  final bool entrata;
  final String categoria;
  final String descrizione;
  final double importo;
  final String metodo;

  Movimento({
    required this.id,
    required this.data,
    required this.entrata,
    required this.categoria,
    required this.descrizione,
    required this.importo,
    required this.metodo,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'data': data.toIso8601String(),
    'entrata': entrata,
    'categoria': categoria,
    'descrizione': descrizione,
    'importo': importo,
    'metodo': metodo,
  };

  factory Movimento.fromJson(Map<String, dynamic> j) {
    final importoRaw = j['importo'];
    final importo = importoRaw is num
        ? importoRaw.toDouble()
        : double.tryParse(importoRaw.toString().replaceAll(',', '.'));
    final data = DateTime.tryParse((j['data'] ?? '').toString());
    if (data == null || importo == null || importo <= 0) {
      throw const FormatException('Movimento non valido');
    }
    return Movimento(
      id: (j['id'] ?? '').toString().isEmpty
          ? '${data.microsecondsSinceEpoch}-${categoriaCanoniche((j['categoria'] ?? 'Altre').toString(), const [])}'
          : j['id'].toString(),
      data: data,
      entrata: j['entrata'] == true,
      categoria: (j['categoria'] ?? 'Altre').toString().trim().isEmpty
          ? 'Altre'
          : (j['categoria'] ?? 'Altre').toString().trim(),
      descrizione: (j['descrizione'] ?? '').toString(),
      importo: importo,
      metodo: (j['metodo'] ?? 'Contanti').toString().trim().isEmpty
          ? 'Contanti'
          : (j['metodo'] ?? 'Contanti').toString().trim(),
    );
  }

  String get impronta => [
    data.toIso8601String(),
    entrata ? 'entrata' : 'spesa',
    normalizzaTesto(categoria),
    normalizzaTesto(descrizione),
    (importo * 100).round().toString(),
    normalizzaTesto(metodo),
  ].join('|');
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GestioneFamiliareApp());
}

class GestioneFamiliareApp extends StatefulWidget {
  const GestioneFamiliareApp({super.key});
  @override
  State<GestioneFamiliareApp> createState() => _AppState();
}

class _AppState extends State<GestioneFamiliareApp> {
  static const _chiaveMovimenti = 'movimenti';
  static const _chiaveBackupAuto = 'movimenti_backup_automatico';
  static const _chiaveBackupAutoData = 'movimenti_backup_automatico_data';

  List<Movimento> movimenti = [];
  bool _caricato = false;
  String? _avvisoCaricamento;
  DateTime? _dataBackupAutomatico;
  bool _haBackupAutomatico = false;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  List<Movimento> _decodificaMovimenti(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException('Archivio movimenti non valido');
    }
    return decoded
        .map((e) => Movimento.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _carica() async {
    final p = await SharedPreferences.getInstance();
    _dataBackupAutomatico = DateTime.tryParse(
      p.getString(_chiaveBackupAutoData) ?? '',
    );
    _haBackupAutomatico = p.containsKey(_chiaveBackupAuto);
    try {
      final raw = p.getString(_chiaveMovimenti) ?? '[]';
      final caricati = _decodificaMovimenti(raw);
      if (!mounted) return;
      setState(() {
        movimenti = caricati;
        _caricato = true;
      });
    } catch (_) {
      // Non partire mai in silenzio con un archivio vuoto: prova il backup
      // automatico e conserva comunque il contenuto illeggibile.
      try {
        final rawBackup = p.getString(_chiaveBackupAuto);
        if (rawBackup == null) throw const FormatException('Nessun backup');
        final ripristinati = _decodificaMovimenti(rawBackup);
        if (!mounted) return;
        setState(() {
          movimenti = ripristinati;
          _caricato = true;
          _avvisoCaricamento =
              'I dati principali erano illeggibili: è stato ripristinato il backup automatico interno.';
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          movimenti = [];
          _caricato = true;
          _avvisoCaricamento =
              'I dati salvati risultano illeggibili e non è disponibile un backup automatico valido. Importa un backup JSON prima di inserire nuovi movimenti.';
        });
      }
    }
  }

  Future<void> _creaBackupAutomatico() async {
    final p = await SharedPreferences.getInstance();
    final attuale = p.getString(_chiaveMovimenti);
    if (attuale != null) {
      // Copia solo un archivio valido, così un dato già corrotto non
      // sostituisce l'ultimo backup buono.
      _decodificaMovimenti(attuale);
      await p.setString(_chiaveBackupAuto, attuale);
      final adesso = DateTime.now();
      await p.setString(_chiaveBackupAutoData, adesso.toIso8601String());
      _haBackupAutomatico = true;
      _dataBackupAutomatico = adesso;
    }
  }

  Future<void> _salva({bool backupPrima = true}) async {
    if (backupPrima) {
      try {
        await _creaBackupAutomatico();
      } catch (_) {
        // Se l'archivio precedente è corrotto, il backup buono resta intatto.
      }
    }
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _chiaveMovimenti,
      jsonEncode(movimenti.map((e) => e.toJson()).toList()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _aggiungi(Movimento m) async {
    setState(() => movimenti.add(m));
    await _salva();
  }

  Future<void> _elimina(String id) async {
    setState(() => movimenti.removeWhere((m) => m.id == id));
    await _salva();
  }

  Future<void> _modifica(Movimento m) async {
    final i = movimenti.indexWhere((x) => x.id == m.id);
    if (i >= 0) {
      setState(() => movimenti[i] = m);
      await _salva();
    }
  }

  Future<void> _esporta() async {
    final dati = jsonEncode({
      'app': 'Gestione Familiare',
      'versione': 2,
      'movimenti': movimenti.map((e) => e.toJson()).toList(),
    });
    final oggi = DateTime.now();
    final nome =
        'gestione_familiare_backup_${oggi.year}${oggi.month.toString().padLeft(2, '0')}${oggi.day.toString().padLeft(2, '0')}.json';
    await Share.shareXFiles([
      XFile.fromData(
        Uint8List.fromList(utf8.encode(dati)),
        name: nome,
        mimeType: 'application/json',
      ),
    ], text: 'Backup dati Gestione Familiare');
  }

  Future<void> _importa(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (result == null || result.files.single.bytes == null) return;
    try {
      final testo = utf8.decode(result.files.single.bytes!);
      final dati = jsonDecode(testo);
      if (dati is! Map<String, dynamic> || dati['movimenti'] is! List) {
        throw const FormatException('Backup non valido');
      }
      final app = (dati['app'] ?? '').toString();
      if (app.isNotEmpty && app != 'Gestione Familiare') {
        throw const FormatException('Backup di un’altra app');
      }
      final importatiGrezzi = (dati['movimenti'] as List<dynamic>)
          .map((e) => Movimento.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();

      // Rimuove duplicati già presenti dentro il file.
      final visti = <String>{};
      final importati = <Movimento>[];
      for (final m in importatiGrezzi) {
        if (visti.add('${m.id}|${m.impronta}')) importati.add(m);
      }
      if (importati.isEmpty) {
        throw const FormatException('Backup vuoto');
      }
      importati.sort((a, b) => a.data.compareTo(b.data));
      final periodo =
          '${dataIt(importati.first.data)} – ${dataIt(importati.last.data)}';

      if (!context.mounted) return;
      final scelta = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Importare il backup?'),
          content: Text(
            'Il file contiene ${importati.length} movimenti ($periodo).\n\n'
            'Nell’app ce ne sono attualmente ${movimenti.length}.\n\n'
            'Unisci aggiunge solo quelli non già presenti. Sostituisci elimina i movimenti attuali dopo aver creato un backup automatico interno.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ANNULLA'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'unisci'),
              child: const Text('UNISCI'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'sostituisci'),
              child: const Text('SOSTITUISCI'),
            ),
          ],
        ),
      );
      if (scelta == null) return;

      var aggiunti = 0;
      if (scelta == 'sostituisci') {
        setState(() => movimenti = importati);
        aggiunti = importati.length;
      } else {
        final ids = movimenti.map((m) => m.id).toSet();
        final impronte = movimenti.map((m) => m.impronta).toSet();
        final nuovi = importati
            .where((m) => !ids.contains(m.id) && !impronte.contains(m.impronta))
            .toList();
        aggiunti = nuovi.length;
        setState(() => movimenti = [...movimenti, ...nuovi]);
      }
      await _salva();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              scelta == 'sostituisci'
                  ? 'Backup importato: ${importati.length} movimenti.'
                  : 'Importazione completata: $aggiunti nuovi movimenti aggiunti.',
            ),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('File di backup non valido.')),
        );
      }
    }
  }

  Future<void> _ripristinaBackupAutomatico(BuildContext context) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_chiaveBackupAuto);
    if (raw == null) return;
    try {
      final ripristinati = _decodificaMovimenti(raw);
      if (!context.mounted) return;
      final conferma = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ripristinare il backup automatico?'),
          content: Text(
            'Verranno ripristinati ${ripristinati.length} movimenti. Prima del ripristino verrà conservata una copia dello stato attuale.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ANNULLA'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('RIPRISTINA'),
            ),
          ],
        ),
      );
      if (conferma != true) return;
      setState(() => movimenti = ripristinati);
      await _salva();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Backup automatico ripristinato.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Backup automatico non valido.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xff5b4b9a));
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Gestione Familiare',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xffeee9f6),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: const Color(0xfff5f1fa),
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xffebe7f2)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xfff5f1fa),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 15,
            vertical: 16,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xffe8e2f0)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xffe8e2f0)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xff5b4b9a), width: 1.5),
          ),
        ),
      ),
      home: !_caricato
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : HomePage(
              movimenti: movimenti,
              onAdd: _aggiungi,
              onDelete: _elimina,
              onEdit: _modifica,
              onExport: _esporta,
              onImport: _importa,
              onRestoreAutoBackup: _ripristinaBackupAutomatico,
              avvisoCaricamento: _avvisoCaricamento,
              haBackupAutomatico: _haBackupAutomatico,
              dataBackupAutomatico: _dataBackupAutomatico,
            ),
    );
  }
}

class HomePage extends StatefulWidget {
  final List<Movimento> movimenti;
  final void Function(Movimento) onAdd;
  final void Function(String) onDelete;
  final void Function(Movimento) onEdit;
  final Future<void> Function() onExport;
  final Future<void> Function(BuildContext) onImport;
  final Future<void> Function(BuildContext) onRestoreAutoBackup;
  final String? avvisoCaricamento;
  final bool haBackupAutomatico;
  final DateTime? dataBackupAutomatico;

  const HomePage({
    super.key,
    required this.movimenti,
    required this.onAdd,
    required this.onDelete,
    required this.onEdit,
    required this.onExport,
    required this.onImport,
    required this.onRestoreAutoBackup,
    this.avvisoCaricamento,
    this.haBackupAutomatico = false,
    this.dataBackupAutomatico,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  DateTime mese = DateTime(DateTime.now().year, DateTime.now().month);
  final _ricerca = TextEditingController();
  String _filtroTipo = 'Tutti';
  String _filtroMetodo = 'Tutti';
  String _filtroCategoria = 'Tutte';

  @override
  void dispose() {
    _ricerca.dispose();
    super.dispose();
  }

  List<Movimento> get delMese {
    final list = widget.movimenti
        .where((m) => m.data.year == mese.year && m.data.month == mese.month)
        .toList();
    list.sort((a, b) => b.data.compareTo(a.data));
    return list;
  }

  List<Movimento> get precedenti => widget.movimenti
      .where(
        (m) =>
            m.data.year < mese.year ||
            (m.data.year == mese.year && m.data.month < mese.month),
      )
      .toList();

  double somma(Iterable<Movimento> ms, bool entrata) =>
      ms.where((m) => m.entrata == entrata).fold(0.0, (s, m) => s + m.importo);

  double get entrate => somma(delMese, true);
  double get uscite => somma(delMese, false);
  double get saldoMese => entrate - uscite;

  // Il saldo di chiusura di ogni mese diventa automaticamente il saldo
  // iniziale del mese successivo.
  double get saldoIniziale =>
      somma(precedenti, true) - somma(precedenti, false);
  double get saldoFinale => saldoIniziale + saldoMese;

  DateTime get _fineMeseSelezionato =>
      DateTime(mese.year, mese.month + 1, 0, 23, 59, 59);

  double _saldoMetodo(String metodo) => widget.movimenti
      .where((m) => m.metodo == metodo && !m.data.isAfter(_fineMeseSelezionato))
      .fold(0.0, (s, m) => s + (m.entrata ? m.importo : -m.importo));

  double get contanti => _saldoMetodo('Contanti');
  double get banca => _saldoMetodo('Banca');

  int get movimentiFuturi => widget.movimenti
      .where((m) => m.data.isAfter(_fineMeseSelezionato))
      .length;

  List<String> get categorieDelMese {
    final map = <String, String>{};
    for (final m in delMese) {
      map[normalizzaTesto(m.categoria)] = m.categoria;
    }
    final valori = map.values.toList()
      ..sort((a, b) => normalizzaTesto(a).compareTo(normalizzaTesto(b)));
    return valori;
  }

  List<Movimento> get movimentiFiltrati {
    final q = normalizzaTesto(_ricerca.text);
    return delMese.where((m) {
      final testoOk =
          q.isEmpty ||
          normalizzaTesto(m.categoria).contains(q) ||
          normalizzaTesto(m.descrizione).contains(q);
      final tipoOk =
          _filtroTipo == 'Tutti' ||
          (_filtroTipo == 'Entrate' && m.entrata) ||
          (_filtroTipo == 'Spese' && !m.entrata);
      final metodoOk = _filtroMetodo == 'Tutti' || m.metodo == _filtroMetodo;
      final categoriaOk =
          _filtroCategoria == 'Tutte' ||
          normalizzaTesto(m.categoria) == normalizzaTesto(_filtroCategoria);
      return testoOk && tipoOk && metodoOk && categoriaOk;
    }).toList();
  }

  List<String> categorieEsistenti(bool entrata) {
    final conteggi = <String, int>{};
    final nomi = <String, String>{};
    for (final m in widget.movimenti.where((m) => m.entrata == entrata)) {
      final chiave = normalizzaTesto(m.categoria);
      conteggi[chiave] = (conteggi[chiave] ?? 0) + 1;
      nomi[chiave] = m.categoria;
    }
    final chiavi = conteggi.keys.toList()
      ..sort((a, b) => conteggi[b]!.compareTo(conteggi[a]!));
    return chiavi.map((k) => nomi[k]!).toList();
  }

  Map<String, double> categorie(bool entrata) {
    final map = <String, double>{};
    for (final m in delMese.where((m) => m.entrata == entrata)) {
      map[m.categoria] = (map[m.categoria] ?? 0) + m.importo;
    }
    return map;
  }

  Future<void> _nuovo({required bool entrata}) async {
    final m = await Navigator.push<Movimento>(
      context,
      MaterialPageRoute(
        builder: (_) => MovimentoPage(
          entrata: entrata,
          categorieEntrate: categorieEsistenti(true),
          categorieSpese: categorieEsistenti(false),
        ),
      ),
    );
    if (m != null) widget.onAdd(m);
  }

  Future<void> _edit(Movimento old) async {
    final m = await Navigator.push<Movimento>(
      context,
      MaterialPageRoute(
        builder: (_) => MovimentoPage(
          entrata: old.entrata,
          movimento: old,
          categorieEntrate: categorieEsistenti(true),
          categorieSpese: categorieEsistenti(false),
        ),
      ),
    );
    if (m != null) widget.onEdit(m);
  }

  void _cambiaMese(int delta) =>
      setState(() => mese = DateTime(mese.year, mese.month + delta));

  @override
  Widget build(BuildContext context) {
    final titoli = [
      'Gestione Familiare',
      'Movimenti',
      'Analisi',
      'Backup e dati',
    ];
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              titoli[_tab],
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
            ),
            Text(
              meseIt(mese),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        actions: [
          if (_tab != 3)
            IconButton(
              tooltip: 'Seleziona mese',
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: mese,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (d != null) setState(() => mese = DateTime(d.year, d.month));
              },
              icon: const Icon(Icons.calendar_month_outlined),
            ),
          if (_tab == 3)
            const Padding(
              padding: EdgeInsets.only(right: 14),
              child: Icon(Icons.settings_outlined),
            ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          _paginaHome(),
          _paginaMovimenti(),
          _paginaAnalisi(),
          _paginaBackup(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Movimenti',
          ),
          NavigationDestination(
            icon: Icon(Icons.pie_chart_outline),
            selectedIcon: Icon(Icons.pie_chart),
            label: 'Analisi',
          ),
          NavigationDestination(
            icon: Icon(Icons.cloud_sync_outlined),
            selectedIcon: Icon(Icons.cloud_sync),
            label: 'Backup',
          ),
        ],
      ),
    );
  }

  Widget _paginaHome() {
    final recenti = delMese.take(4).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 24, top: 4),
      children: [
        if (widget.avvisoCaricamento != null)
          Card(
            color: const Color(0xfffff3cd),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xff8a6d00),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(widget.avvisoCaricamento!)),
                ],
              ),
            ),
          ),
        _meseBar(),
        _riepilogo(),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 2),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'GESTIONE RAPIDA',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .9,
                    color: Color(0xff5b4b9a),
                  ),
                ),
              ),
              Text(
                '${delMese.length} registrazioni',
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey.shade700,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        _azioni(),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'ULTIMI MOVIMENTI',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .5,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _tab = 1),
                      child: const Text('Vedi tutti'),
                    ),
                  ],
                ),
                if (recenti.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Center(
                      child: Text('Ancora nessun movimento questo mese.'),
                    ),
                  )
                else
                  ...recenti.map(
                    (m) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: m.entrata
                            ? const Color(0xffe8f6ed)
                            : const Color(0xffffeeee),
                        child: Icon(
                          m.entrata ? Icons.arrow_downward : Icons.arrow_upward,
                          color: m.entrata
                              ? Colors.green.shade700
                              : Colors.red.shade700,
                        ),
                      ),
                      title: Text(
                        m.categoria,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      subtitle: Text('${dataIt(m.data)} • ${m.metodo}'),
                      trailing: Text(
                        '${m.entrata ? '+' : '-'} ${euro(m.importo)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: m.entrata
                              ? Colors.green.shade700
                              : Colors.red.shade700,
                        ),
                      ),
                      onTap: () => _edit(m),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _paginaMovimenti() {
    final filtrati = movimentiFiltrati;
    final saldoFiltrato = filtrati.fold<double>(
      0,
      (s, m) => s + (m.entrata ? m.importo : -m.importo),
    );
    final categorie = categorieDelMese;
    if (_filtroCategoria != 'Tutte' &&
        !categorie.any(
          (c) => normalizzaTesto(c) == normalizzaTesto(_filtroCategoria),
        )) {
      _filtroCategoria = 'Tutte';
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 24, top: 4),
      children: [
        _meseBar(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _ricerca,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Cerca categoria o descrizione',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _ricerca.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Cancella ricerca',
                      onPressed: () => setState(() => _ricerca.clear()),
                      icon: const Icon(Icons.clear),
                    ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tipo in ['Tutti', 'Entrate', 'Spese'])
                ChoiceChip(
                  label: Text(tipo),
                  selected: _filtroTipo == tipo,
                  onSelected: (_) => setState(() => _filtroTipo = tipo),
                ),
              for (final metodo in ['Tutti', 'Contanti', 'Banca'])
                ChoiceChip(
                  label: Text(metodo == 'Tutti' ? 'Ogni metodo' : metodo),
                  selected: _filtroMetodo == metodo,
                  onSelected: (_) => setState(() => _filtroMetodo = metodo),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: DropdownButtonFormField<String>(
            initialValue: _filtroCategoria,
            decoration: const InputDecoration(
              labelText: 'Categoria',
              prefixIcon: Icon(Icons.category_outlined),
            ),
            items: [
              const DropdownMenuItem(
                value: 'Tutte',
                child: Text('Tutte le categorie'),
              ),
              ...categorie.map(
                (c) => DropdownMenuItem(value: c, child: Text(c)),
              ),
            ],
            onChanged: (v) => setState(() => _filtroCategoria = v ?? 'Tutte'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
          child: Row(
            children: [
              Expanded(
                child: _paginaStat(
                  'MOVIMENTI',
                  '${filtrati.length}',
                  Icons.receipt_long_outlined,
                  const Color(0xff5b4b9a),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _paginaStat(
                  'SALDO FILTRATO',
                  euro(saldoFiltrato),
                  Icons.account_balance_wallet_outlined,
                  saldoFiltrato >= 0
                      ? Colors.green.shade700
                      : Colors.red.shade700,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: const Text(
            'AGGIUNGI UN MOVIMENTO',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: .8,
              color: Color(0xff5b4b9a),
            ),
          ),
        ),
        _azioni(),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: const Text(
            'ELENCO COMPLETO',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: .8,
              color: Color(0xff5b4b9a),
            ),
          ),
        ),
        _movimentiSection(filtrati),
      ],
    );
  }

  Widget _paginaAnalisi() {
    final entrateCat = categorie(true);
    final usciteCat = categorie(false);
    final totale = entrate + uscite;
    final percentuale = totale == 0 ? 0.0 : entrate / totale;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24, top: 4),
      children: [
        _meseBar(),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 3),
          child: const Text(
            'I NUMERI DEL MESE',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: .9,
              color: Color(0xff5b4b9a),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: _paginaStat(
                  'ENTRATE',
                  euro(entrate),
                  Icons.south_west_rounded,
                  Colors.green.shade700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _paginaStat(
                  'USCITE',
                  euro(uscite),
                  Icons.north_east_rounded,
                  Colors.red.shade700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _paginaStat(
                  'SALDO',
                  euro(entrate - uscite),
                  Icons.account_balance_wallet_outlined,
                  (entrate - uscite) >= 0
                      ? const Color(0xff5b4b9a)
                      : Colors.red.shade700,
                ),
              ),
            ],
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'COME SI COMPONE IL BILANCIO',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .6,
                    color: Color(0xff5b4b9a),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Incidenza entrate'),
                    Text(
                      '${(percentuale * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LinearProgressIndicator(
                    value: percentuale,
                    minHeight: 16,
                    backgroundColor: const Color(0xffffeeee),
                    color: Colors.green.shade600,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Confronto tra entrate e uscite del mese selezionato.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
        ),
        _sezioneCategorie('ENTRATE PER CATEGORIA', entrateCat, true),
        _sezioneCategorie('SPESE PER CATEGORIA', usciteCat, false),
      ],
    );
  }

  Widget _paginaStat(String label, String value, IconData icon, Color color) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 15),
        decoration: BoxDecoration(
          color: const Color(0xfff5f1fa),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xffe8e2f0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 21),
            const SizedBox(height: 9),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w800,
                letterSpacing: .4,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _paginaBackup() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.shield_outlined,
                size: 32,
                color: Color(0xff5b4b9a),
              ),
              const SizedBox(height: 10),
              const Text(
                'Proteggi i tuoi dati',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Crea una copia di sicurezza dei tuoi movimenti oppure ripristina un backup precedente.',
                style: TextStyle(color: Colors.grey.shade700, height: 1.4),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    radius: 23,
                    backgroundColor: Color(0xffeee9f7),
                    child: Icon(Icons.upload_file, color: Color(0xff5b4b9a)),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Esporta backup',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Crea una copia di sicurezza dei movimenti.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: widget.onExport,
                  icon: const Icon(Icons.save_alt),
                  label: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'ESPORTA I MIEI DATI',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        letterSpacing: .4,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    radius: 23,
                    backgroundColor: Color(0xffeee9f7),
                    child: Icon(Icons.download, color: Color(0xff5b4b9a)),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Importa backup',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Recupera i dati da una copia precedente.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => widget.onImport(context),
                  icon: const Icon(Icons.restore),
                  label: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'IMPORTA UN BACKUP',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        letterSpacing: .4,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      if (widget.haBackupAutomatico) ...[
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Backup automatico interno',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.dataBackupAutomatico == null
                      ? 'È disponibile una copia interna precedente.'
                      : 'Ultima copia interna: ${dataIt(widget.dataBackupAutomatico!)}',
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => widget.onRestoreAutoBackup(context),
                    icon: const Icon(Icons.history),
                    label: const Text('RIPRISTINA BACKUP AUTOMATICO'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.info_outline, color: Color(0xff5b4b9a)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'I dati sono conservati sul dispositivo. Ti consigliamo di esportare periodicamente un backup.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _meseBar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: Container(
      decoration: BoxDecoration(
        color: const Color(0xfff5f1fa),
        border: Border.all(color: const Color(0xffebe7f2)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: () => _cambiaMese(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Text(
            meseIt(mese),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: .4,
            ),
          ),
          IconButton(
            onPressed: () => _cambiaMese(1),
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: 'Scegli mese',
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: mese,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (d != null) setState(() => mese = DateTime(d.year, d.month));
            },
            icon: const Icon(Icons.calendar_month),
          ),
        ],
      ),
    ),
  );

  Widget _riepilogo() => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'SITUAZIONE DEL MESE',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _numeroBox(
                  'Saldo iniziale',
                  saldoIniziale,
                  Icons.login_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _numeroBox(
                  'Saldo finale',
                  saldoFinale,
                  Icons.account_balance_wallet_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _miniBox(
                  'Entrate',
                  entrate,
                  Icons.arrow_downward_rounded,
                  true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _miniBox(
                  'Spese',
                  uscite,
                  Icons.arrow_upward_rounded,
                  false,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _portafoglio(
                  'Contanti a fine mese',
                  contanti,
                  Icons.payments_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _portafoglio(
                  'Banca a fine mese',
                  banca,
                  Icons.account_balance_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            movimentiFuturi == 0
                ? 'Il saldo finale di ${meseIt(mese)} viene riportato automaticamente come saldo iniziale del mese successivo.'
                : 'Contanti e Banca sono calcolati a fine ${meseIt(mese)}; $movimentiFuturi movimenti successivi non sono inclusi.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
        ],
      ),
    ),
  );

  Widget _numeroBox(String label, double value, IconData icon) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: const Color(0xfff0edf7),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: const Color(0xff5b4b9a)),
        const SizedBox(height: 7),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
        ),
        const SizedBox(height: 2),
        Text(
          euro(value),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
        ),
      ],
    ),
  );

  Widget _miniBox(String label, double value, IconData icon, bool positivo) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: positivo ? const Color(0xffeaf7ef) : const Color(0xffffeeee),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            CircleAvatar(radius: 16, child: Icon(icon, size: 17)),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 11)),
                  Text(
                    euro(value),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _portafoglio(String label, double value, IconData icon) => Row(
    children: [
      Icon(icon, size: 18, color: const Color(0xff5b4b9a)),
      const SizedBox(width: 7),
      Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
      Text(
        euro(value),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
    ],
  );

  Widget _azioni() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
    child: Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => _nuovo(entrata: true),
            icon: const Icon(Icons.add_circle_outline),
            label: const Text('ENTRATA'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => _nuovo(entrata: false),
            icon: const Icon(Icons.remove_circle_outline),
            label: const Text('SPESA'),
          ),
        ),
      ],
    ),
  );

  Widget _sezioneCategorie(
    String titolo,
    Map<String, double> dati,
    bool entrata,
  ) {
    final entries = dati.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 10),
        child: Column(
          children: [
            Row(
              children: [
                Icon(
                  entrata ? Icons.trending_up : Icons.pie_chart_outline,
                  size: 20,
                  color: const Color(0xff5b4b9a),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    titolo,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .5,
                    ),
                  ),
                ),
                Text(
                  euro(entries.fold(0.0, (s, e) => s + e.value)),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Nessun dato salvato questo mese.',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              )
            else
              ...entries.map((e) => _categoriaRow(e.key, e.value, entrata)),
          ],
        ),
      ),
    );
  }

  Widget _categoriaRow(String nome, double valore, bool entrata) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: const Color(0xfff0edf7),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(
            _iconaCategoria(nome),
            size: 19,
            color: const Color(0xff5b4b9a),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            nome,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Text(
          '${entrata ? '+' : '-'} ${euro(valore)}',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: entrata ? Colors.green.shade700 : Colors.red.shade700,
          ),
        ),
      ],
    ),
  );

  Widget _movimentiSection(List<Movimento> lista) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'MOVIMENTI SALVATI',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              letterSpacing: .7,
              color: Color(0xff5b4b9a),
            ),
          ),
          const SizedBox(height: 6),
          if (lista.isEmpty)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Center(
                child: Text('Nessun movimento corrisponde ai filtri.'),
              ),
            )
          else
            ...lista.map(
              (m) => ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => _edit(m),
                leading: CircleAvatar(
                  backgroundColor: m.entrata
                      ? const Color(0xffe8f6ed)
                      : const Color(0xffffeeee),
                  child: Icon(
                    m.entrata ? Icons.arrow_downward : Icons.arrow_upward,
                    size: 18,
                    color: m.entrata
                        ? Colors.green.shade700
                        : Colors.red.shade700,
                  ),
                ),
                title: Text(
                  m.categoria,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                subtitle: Text(
                  '${dataIt(m.data)} • ${m.metodo}${m.descrizione.isEmpty ? '' : ' • ${m.descrizione}'}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${m.entrata ? '+' : '-'} ${euro(m.importo)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: m.entrata
                            ? Colors.green.shade700
                            : Colors.red.shade700,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Elimina movimento',
                      icon: const Icon(Icons.delete_outline),
                      color: Colors.red.shade600,
                      onPressed: () => _confermaEliminazione(m),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Future<void> _confermaEliminazione(Movimento m) async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminare il movimento?'),
        content: Text(
          'Vuoi eliminare il movimento "${m.categoria}" di ${euro(m.importo)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (conferma == true) {
      widget.onDelete(m.id);
    }
  }

  IconData _iconaCategoria(String c) {
    switch (c) {
      case 'Stipendio':
        return Icons.work_outline;
      case 'Banca':
        return Icons.account_balance;
      case 'Extra':
        return Icons.add_business;
      case 'Acqua':
        return Icons.water_drop_outlined;
      case 'Luce':
        return Icons.lightbulb_outline;
      case 'Gas':
        return Icons.local_fire_department_outlined;
      case 'Internet':
        return Icons.wifi;
      case 'Benzina':
        return Icons.local_gas_station_outlined;
      case 'Bollo auto':
        return Icons.directions_car_outlined;
      case 'Assicurazione':
        return Icons.shield_outlined;
      case 'Condominio':
        return Icons.apartment_outlined;
      default:
        return Icons.receipt_long_outlined;
    }
  }
}

class MovimentoPage extends StatefulWidget {
  final bool entrata;
  final Movimento? movimento;
  final List<String> categorieEntrate;
  final List<String> categorieSpese;
  const MovimentoPage({
    super.key,
    required this.entrata,
    this.movimento,
    this.categorieEntrate = const [],
    this.categorieSpese = const [],
  });
  @override
  State<MovimentoPage> createState() => _MovimentoPageState();
}

class _MovimentoPageState extends State<MovimentoPage> {
  late bool entrata;
  late DateTime data;
  late String categoria;
  late String metodo;
  final descrizione = TextEditingController();
  final importo = TextEditingController();

  static const entrate = ['Stipendio', 'Banca', 'Extra'];
  // Le categorie di spesa partono vuote: l'utente le crea liberamente.

  @override
  void initState() {
    super.initState();
    final m = widget.movimento;
    entrata = m?.entrata ?? widget.entrata;
    data = m?.data ?? DateTime.now();
    categoria = m?.categoria ?? (entrata ? entrate.first : '');
    metodo = m?.metodo ?? 'Contanti';
    descrizione.text = m?.descrizione ?? '';
    importo.text = m == null ? '' : m.importo.toStringAsFixed(2);
  }

  @override
  void dispose() {
    descrizione.dispose();
    importo.dispose();
    super.dispose();
  }

  Future<void> _data() async {
    final d = await showDatePicker(
      context: context,
      initialDate: data,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => data = d);
  }

  void _salva() {
    if (!entrata && categoria.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Inserisci il nome della categoria di spesa.'),
        ),
      );
      return;
    }
    final v = double.tryParse(importo.text.replaceAll(',', '.'));
    if (v == null || v <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Inserisci un importo valido.')),
      );
      return;
    }
    final categoriaFinale = categoriaCanoniche(
      categoria,
      entrata ? widget.categorieEntrate : widget.categorieSpese,
    );
    Navigator.pop(
      context,
      Movimento(
        id:
            widget.movimento?.id ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        data: data,
        entrata: entrata,
        categoria: categoriaFinale,
        descrizione: descrizione.text.trim(),
        importo: v,
        metodo: metodo,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.movimento == null
            ? (entrata ? 'Nuova entrata' : 'Nuova spesa')
            : 'Modifica movimento',
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: true,
              label: Text('Entrata'),
              icon: Icon(Icons.add),
            ),
            ButtonSegment(
              value: false,
              label: Text('Spesa'),
              icon: Icon(Icons.remove),
            ),
          ],
          selected: {entrata},
          onSelectionChanged: (s) => setState(() {
            entrata = s.first;
            categoria = entrata ? entrate.first : '';
          }),
        ),
        const SizedBox(height: 18),
        ListTile(
          contentPadding: EdgeInsets.zero,
          tileColor: const Color(0xfff5f1fa),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: const Text(
            'Data',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(dataIt(data)),
          trailing: IconButton(
            onPressed: _data,
            icon: const Icon(Icons.calendar_today),
          ),
        ),
        const SizedBox(height: 12),
        if (entrata)
          DropdownButtonFormField<String>(
            key: const ValueKey('categoria-entrata'),
            initialValue: categoria.isEmpty ? entrate.first : categoria,
            decoration: const InputDecoration(labelText: 'Categoria'),
            items: <String>{
              ...entrate,
              ...widget.categorieEntrate,
              if (categoria.isNotEmpty) categoria,
            }.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) {
              if (v != null) setState(() => categoria = v);
            },
          )
        else
          Autocomplete<String>(
            key: const ValueKey('categoria-spesa'),
            initialValue: TextEditingValue(text: categoria),
            optionsBuilder: (value) {
              final q = normalizzaTesto(value.text);
              if (q.isEmpty) return widget.categorieSpese.take(8);
              return widget.categorieSpese
                  .where((c) => normalizzaTesto(c).contains(q))
                  .take(8);
            },
            onSelected: (v) => categoria = v,
            fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
              return TextFormField(
                controller: controller,
                focusNode: focusNode,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Categoria di spesa',
                  hintText:
                      'Scegli una categoria esistente o scrivine una nuova',
                  prefixIcon: Icon(Icons.edit_outlined),
                ),
                onChanged: (v) => categoria = v.trim(),
              );
            },
          ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: metodo,
          decoration: const InputDecoration(labelText: 'Dove / metodo'),
          items: <String>{
            'Contanti',
            'Banca',
            metodo,
          }.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
          onChanged: (v) {
            if (v != null) setState(() => metodo = v);
          },
        ),
        const SizedBox(height: 14),
        TextField(
          controller: descrizione,
          decoration: const InputDecoration(
            labelText: 'Descrizione (facoltativa)',
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: importo,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Importo €'),
        ),
        const SizedBox(height: 26),
        FilledButton.icon(
          onPressed: _salva,
          icon: const Icon(Icons.check),
          label: const Padding(
            padding: EdgeInsets.all(12),
            child: Text('SALVA MOVIMENTO'),
          ),
        ),
      ],
    ),
  );
}
