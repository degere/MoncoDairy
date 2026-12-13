import 'package:flutter/material.dart';
import '../core/auth_service.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/salud_widgets.dart';
import 'sensor_detail_screen.dart';

class CorralDetailScreen extends StatelessWidget {
  final Corral corral;
  const CorralDetailScreen({super.key, required this.corral});

  @override
  Widget build(BuildContext context) {
    final critico = corral.nivelHumedad == Nivel.critico;
    final humedad = corral.humedad;
    final temperatura = corral.temperatura;
    return Scaffold(
      appBar: AppBar(
        title: Text(corral.nombre, style: const TextStyle(fontSize: 16)),
        actions: const [
          Padding(padding: EdgeInsets.only(right: 16), child: ConexionBadge())
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('${corral.nombre} — ${corral.descripcion}',
              style: const TextStyle(
                  color: AppColors.green, fontWeight: FontWeight.w600)),
          Text(
            corral.enVivo
                ? 'Sensor en vivo · actualizado ${haceCuanto(corral.actualizado)}'
                : 'Datos simulados (sin sensor)',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          const SizedBox(height: 14),
          if (critico && humedad != null) ...[
            AppCard(
              color: AppColors.redSoft,
              borderColor: AppColors.red,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(children: [
                      Icon(Icons.warning_amber_rounded,
                          color: AppColors.red, size: 20),
                      SizedBox(width: 6),
                      Expanded(
                          child: Text('AVISO PREVENTIVO',
                              style: TextStyle(
                                  color: AppColors.red,
                                  fontWeight: FontWeight.w600))),
                      Pill('URGENTE', bg: Colors.white, fg: AppColors.red),
                    ]),
                    const SizedBox(height: 8),
                    const Text('Humedad alta',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Nivel actual:',
                              style: TextStyle(fontSize: 12)),
                          Text('${humedad.toStringAsFixed(0)}%',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                    const SizedBox(height: 8),
                    const Row(children: [
                      Icon(Icons.info_outline, size: 16, color: AppColors.red),
                      SizedBox(width: 6),
                      Text('Posible cambio de paja necesario',
                          style: TextStyle(color: AppColors.red, fontSize: 12)),
                    ]),
                  ]),
            ),
            const SizedBox(height: 12),
          ],
          if (humedad != null) ...[
            _MedidaCard(
              icono: Icons.water_drop,
              iconoColor: AppColors.blue,
              titulo: 'HUMEDAD',
              pill: critico
                  ? const Pill('Crítico',
                      bg: AppColors.redSoft, fg: AppColors.red)
                  : null,
              valor: '${humedad.toStringAsFixed(0)}%',
              valorColor: nivelColor(corral.nivelHumedad),
              detalle: 'Límite seguro: 65%',
              progreso: humedad,
              color: nivelColor(corral.nivelHumedad),
            ),
            const SizedBox(height: 12),
          ],
          if (temperatura != null) ...[
            _MedidaCard(
              icono: Icons.thermostat,
              iconoColor: AppColors.blue,
              titulo: 'TEMPERATURA',
              pill: corral.temperaturaBaja
                  ? const Pill('Baja',
                      bg: AppColors.blueSoft, fg: AppColors.blue)
                  : null,
              valor: '${temperatura.toStringAsFixed(1)} °C',
              valorColor: AppColors.blue,
              detalle: 'Rango óptimo: 12–18 °C',
              progreso: temperatura / 30 * 100,
              color: AppColors.blue,
            ),
            const SizedBox(height: 16),
          ],
          // RBAC: índices de salud y detalle del sensor solo con ver_indices (el lechero solo consulta).
          if (AuthService.instance.puede('ver_indices')) ...[
            PanelIndices(corral: corral),
            const SizedBox(height: 16),
          ],
          if (AuthService.instance.puede('ver_indices'))
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                foregroundColor: AppColors.green,
                side: const BorderSide(color: AppColors.green, width: 1.5),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.manage_search),
              label: const Text('Ver detalle del sensor'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SensorDetailScreen(corral: corral))),
            ),
        ],
      ),
    );
  }
}

class _MedidaCard extends StatelessWidget {
  final IconData icono;
  final Color iconoColor;
  final String titulo;
  final Widget? pill;
  final String valor;
  final Color valorColor;
  final String detalle;
  final double progreso;
  final Color color;

  const _MedidaCard({
    required this.icono,
    required this.iconoColor,
    required this.titulo,
    required this.pill,
    required this.valor,
    required this.valorColor,
    required this.detalle,
    required this.progreso,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icono, size: 18, color: iconoColor),
          const SizedBox(width: 8),
          Expanded(child: Text(titulo, style: const TextStyle(fontSize: 13))),
          if (pill != null) pill!,
        ]),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(valor,
              style: TextStyle(color: valorColor, fontWeight: FontWeight.w600)),
          Text(detalle,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
        ]),
        const SizedBox(height: 8),
        LevelBar(value: progreso, color: color),
      ]),
    );
  }
}
