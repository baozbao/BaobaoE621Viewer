import 'package:dio/dio.dart';

/// Dio 只在请求内部检查令牌；写相册前也要检查，避免已取消任务继续保存。
void throwIfDownloadCancelled(CancelToken? cancelToken) {
  final error = cancelToken?.cancelError;
  if (error != null) throw error;
}
