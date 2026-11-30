import 'package:cloud_functions/cloud_functions.dart';

abstract class AdviceService {
  Future<String> getAdvice();
}

class CallableAdviceService implements AdviceService {
  CallableAdviceService(this.functionName, {this.functions});

  final String functionName;
  final FirebaseFunctions? functions;

  @override
  Future<String> getAdvice() async {
    final callable = (functions ?? FirebaseFunctions.instance).httpsCallable(
      functionName,
    );
    final result = await callable.call<dynamic>();
    final data = Map<String, dynamic>.from(result.data as Map);
    final advice = data['advice'];
    if (advice is! String || advice.trim().isEmpty) {
      throw StateError('The advice service returned an empty response.');
    }
    return advice.trim();
  }
}
