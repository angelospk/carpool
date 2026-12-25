/// Who pays what (specs/IDEAS.md §6): the passenger's budget, the driver's
/// price, the bill on arrival and how the driver is paid.
library;

/// How a driver asks to be paid, as the server calls the modes.
enum PriceMode { formula, own, contribution, free }

class PriceChoice {
  const PriceChoice(this.mode, {this.own});

  /// What an edited route came with.
  factory PriceChoice.fromTerms(Map<String, dynamic> terms) {
    final own = (terms['own_price_eur'] as num?)?.toDouble();
    return switch (terms['pricing_mode']) {
      'free' => const PriceChoice(PriceMode.free),
      'free_contribution' => const PriceChoice(PriceMode.contribution),
      _ => own == null ? const PriceChoice(PriceMode.formula) : PriceChoice(PriceMode.own, own: own),
    };
  }

  final PriceMode mode;

  /// The driver's own figure per seat, when the mode is [PriceMode.own].
  final double? own;

  /// The route's fields for this choice, over the ones it came with.
  Map<String, dynamic> applyTo(Map<String, dynamic> terms) => {
        ...terms,
        'pricing_mode': switch (mode) {
          PriceMode.formula || PriceMode.own => 'formula',
          PriceMode.contribution => 'free_contribution',
          PriceMode.free => 'free',
        },
        'own_price_eur': mode == PriceMode.own ? own : null,
      };
}

/// What a drive costs before anybody shares it, in cents.
class TripCost {
  const TripCost({required this.fuelCents, required this.tollCents});

  final int fuelCents;
  final int tollCents;

  int get total => fuelCents + tollCents;

  /// What one seat pays with [passengers] aboard and the driver, floored to
  /// half a euro of fuel as the server floors it.
  double share(int passengers) =>
      (fuelCents ~/ (passengers + 1) ~/ 50 * 50 + tollCents ~/ (passengers + 1)) / 100;
}

/// How a driver is paid. Shown to their own passengers only.
class PaymentHandles {
  const PaymentHandles({this.revolutTag, this.irisPhone});

  factory PaymentHandles.fromJson(Map<String, dynamic> json) => PaymentHandles(
        revolutTag: json['revolut_tag'] as String?,
        irisPhone: json['iris_phone'] as String?,
      );

  final String? revolutTag;
  final String? irisPhone;
}
