import '../../shared/advice_service.dart';

abstract class FinanceAdviceService implements AdviceService {}

class CallableFinanceAdviceService extends CallableAdviceService
    implements FinanceAdviceService {
  CallableFinanceAdviceService({super.functions})
    : super('getFinanceAdvice');
}
