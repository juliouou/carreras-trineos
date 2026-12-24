import 'package:flutter/material.dart';

/// Hoja informativa de privacidad, datos locales y configuración de endpoint
/// alineada con `mjmirza/app-store-compliance` (transparencia y mínimo privilegio).
Future<void> showSettingsAndComplianceSheet(
  BuildContext context, {
  required String currentServerUrl,
  required ValueChanged<String> onServerUrlChanged,
}) async {
  final controller = TextEditingController(text: currentServerUrl);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF0F172A),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.verified_user, color: Color(0xFF38BDF8)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Privacidad y Conexión del Servidor',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'URL del Backend Rust (Axum)',
                  labelStyle: const TextStyle(color: Colors.white70),
                  hintText: 'http://localhost:8080',
                  filled: true,
                  fillColor: Colors.white10,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    onServerUrlChanged(controller.text.trim());
                    Navigator.pop(ctx);
                  },
                  icon: const Icon(Icons.save),
                  label: const Text('Guardar URL'),
                ),
              ),
              const Divider(height: 28, color: Colors.white24),
              const Text(
                'Cumplimiento App Store / Google Play',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF38BDF8),
                ),
              ),
              const SizedBox(height: 8),
              const _ComplianceBullet(
                title: 'Sin rastreo ni publicidad',
                desc: 'PrivacyInfo.xcprivacy declara NSPrivacyTracking = false.',
              ),
              const _ComplianceBullet(
                title: 'Datos mínimos (Offline-First)',
                desc:
                    'Solo se almacenan alias de piloto, circuito y tiempos de vuelta en SQLite local.',
              ),
              const _ComplianceBullet(
                title: 'Resiliencia sin conexión',
                desc:
                    'En modo avión la app sigue operando localmente sin bloqueos ni pérdida de datos.',
              ),
              const _ComplianceBullet(
                title: 'Red restringida en laboratorio',
                desc:
                    'Android usa network_security_config.xml limitando HTTP local a localhost y 10.0.2.2.',
              ),
            ],
          ),
        ),
      );
    },
  );
  controller.dispose();
}

class _ComplianceBullet extends StatelessWidget {
  const _ComplianceBullet({required this.title, required this.desc});

  final String title;
  final String desc;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.check_circle, size: 18, color: Color(0xFF34D399)),
          const SizedBox(width: 8),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: const TextStyle(color: Colors.white70, fontSize: 13),
                children: [
                  TextSpan(
                    text: '$title: ',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(text: desc),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
