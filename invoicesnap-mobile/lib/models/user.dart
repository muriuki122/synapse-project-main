class User {
  final String id;
  final String fullName;
  final String email;
  final String phoneNumber;
  final String username;
  final String? companyName;
  final String? address;
  final String? logoPath;
  final String? signaturePath;
  final String? kraPin;
  final String? etimsBranchId;
  final String? etimsDeviceSn;
  final String? etimsVscuKey;

  User({
    required this.id,
    required this.fullName,
    required this.email,
    required this.phoneNumber,
    required this.username,
    this.companyName,
    this.address,
    this.logoPath,
    this.signaturePath,
    this.kraPin,
    this.etimsBranchId,
    this.etimsDeviceSn,
    this.etimsVscuKey,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] ?? '',
      fullName: json['full_name'] ?? json['name'] ?? '',
      email: json['email'] ?? '',
      phoneNumber: json['phone_number'] ?? json['phone'] ?? '',
      username: json['username'] ?? '',
      companyName: json['company_name'],
      address: json['address'],
      logoPath: json['logo_path'],
      signaturePath: json['signature_path'],
      kraPin: json['kra_pin'],
      etimsBranchId: json['etims_branch_id'],
      etimsDeviceSn: json['etims_device_sn'],
      etimsVscuKey: json['etims_vscu_key'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'full_name': fullName,
      'email': email,
      'phone_number': phoneNumber,
      'username': username,
      'company_name': companyName,
      'address': address,
      'logo_path': logoPath,
      'signature_path': signaturePath,
      'kra_pin': kraPin,
      'etims_branch_id': etimsBranchId,
      'etims_device_sn': etimsDeviceSn,
      'etims_vscu_key': etimsVscuKey,
    };
  }
}
