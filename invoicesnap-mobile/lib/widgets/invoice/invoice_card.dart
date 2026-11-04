import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/models/invoice_status.dart';

class InvoiceCard extends StatelessWidget {
  final Invoice invoice;
  final VoidCallback? onTap;

  const InvoiceCard({
    super.key,
    required this.invoice,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1F5F9)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Row(
              children: [
                // Icon / Status Indicator
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:
                        _getStatusColor(invoice.status).withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _getStatusIcon(invoice.status),
                    color: _getStatusColor(invoice.status),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 16),

                // Invoice Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        invoice.clientName,
                        style: GoogleFonts.outfit(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '#${invoice.invoiceNumber} • ${invoice.createdAt.day}/${invoice.createdAt.month}/${invoice.createdAt.year}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      if (invoice.etimsSubmission != null) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              invoice.etimsSubmission!.isCertified
                                  ? Icons.verified_rounded
                                  : invoice.etimsSubmission!.needsAttention
                                      ? Icons.error_outline_rounded
                                      : Icons.cloud_upload_outlined,
                              size: 12,
                              color: invoice.etimsSubmission!.isCertified
                                  ? Colors.green
                                  : invoice.etimsSubmission!.needsAttention
                                      ? Colors.orange
                                      : Colors.blueGrey,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              invoice.etimsSubmission!.isCertified
                                  ? 'KRA certified'
                                  : invoice.etimsSubmission!.displayStatus,
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                color: invoice.etimsSubmission!.isCertified
                                    ? Colors.green
                                    : invoice.etimsSubmission!.needsAttention
                                        ? Colors.orange
                                        : Colors.blueGrey,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        if (invoice.etimsSubmission!.isCertified &&
                            invoice.etimsSubmission!.controlUnitNumber !=
                                null) ...[
                          const SizedBox(height: 2),
                          Text(
                            'CU: ${invoice.etimsSubmission!.controlUnitNumber}',
                            style: GoogleFonts.inter(
                              fontSize: 9,
                              color: Colors.blue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                      if (!invoice.isSynced) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.cloud_off_rounded,
                                size: 12, color: Colors.orange),
                            const SizedBox(width: 4),
                            Text(
                              'Syncing...',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                color: Colors.orange,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                // Amount and Action
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${invoice.currency} ${invoice.total.toStringAsFixed(2)}',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 4),
                    _buildStatusBadge(invoice.status),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBadge(InvoiceStatus status) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: _getStatusColor(status).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status.displayName.toUpperCase(),
        style: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: _getStatusColor(status),
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Color _getStatusColor(InvoiceStatus status) {
    switch (status) {
      case InvoiceStatus.draft:
        return Colors.amber;
      case InvoiceStatus.sent:
        return Colors.blue;
      case InvoiceStatus.paid:
        return Colors.green;
      case InvoiceStatus.overdue:
        return Colors.red;
      case InvoiceStatus.cancelled:
        return Colors.grey;
    }
  }

  IconData _getStatusIcon(InvoiceStatus status) {
    switch (status) {
      case InvoiceStatus.draft:
        return Icons.edit_note_rounded;
      case InvoiceStatus.sent:
        return Icons.send_rounded;
      case InvoiceStatus.paid:
        return Icons.check_circle_outline_rounded;
      case InvoiceStatus.overdue:
        return Icons.timer_off_rounded;
      case InvoiceStatus.cancelled:
        return Icons.cancel_outlined;
    }
  }
}
