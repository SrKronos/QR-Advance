import 'package:flutter/material.dart';

import '../state/diagnostico.dart';
import 'theme.dart';

/// Hoja con el registro de diagnóstico: leer, copiar o mandar por WhatsApp.
///
/// Se abre desde el botón de la barra superior del escáner y también desde la
/// pantalla de error de guardado, que es donde el usuario suele preguntarse
/// "¿y ahora qué le mando al que me lo pasó?".
Future<void> mostrarRegistro(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => const _RegistroSheet(),
  );
}

class _RegistroSheet extends StatefulWidget {
  const _RegistroSheet();

  @override
  State<_RegistroSheet> createState() => _RegistroSheetState();
}

class _RegistroSheetState extends State<_RegistroSheet> {
  late String _texto = Diagnostico.i.reporte;
  String? _aviso;

  Future<void> _copiar() async {
    await Diagnostico.i.copiar();
    setState(() => _aviso = 'Copiado al portapapeles');
  }

  Future<void> _compartir() async {
    try {
      await Diagnostico.i.compartir();
      if (mounted) setState(() => _aviso = null);
    } catch (e) {
      Diagnostico.i.fallo('APP', e);
      if (mounted) setState(() => _aviso = 'No se pudo compartir: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final alto = MediaQuery.of(context).size.height;
    return SizedBox(
      height: alto * 0.86,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: kLine,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text(
                  'Diagnóstico',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () {
                    setState(() => _texto = Diagnostico.i.reporte);
                  },
                  icon: const Icon(Icons.refresh, color: kMuted, size: 20),
                  tooltip: 'Actualizar',
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${Diagnostico.i.entorno}\n${Diagnostico.i.pantalla}',
              style: const TextStyle(
                color: kMuted,
                fontSize: 11.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kLine),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    _texto,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      height: 1.45,
                      color: kText,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'No incluye la contraseña ni el contenido del archivo.',
              style: TextStyle(color: kMuted, fontSize: 10.5),
            ),
            if (_aviso != null) ...[
              const SizedBox(height: 8),
              Text(
                _aviso!,
                style: const TextStyle(color: kAccent, fontSize: 11.5),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _copiar,
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kText,
                      side: const BorderSide(color: kLine),
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    label: const Text('Copiar'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: _compartir,
                    icon: const Icon(Icons.share_rounded, size: 17),
                    style: FilledButton.styleFrom(
                      backgroundColor: kAccent,
                      foregroundColor: kBg,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    label: const Text(
                      'Compartir',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
