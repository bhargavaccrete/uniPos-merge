// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'appStore.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$AppStore on _AppStore, Store {
  late final _$isLoggedInAtom = Atom(
    name: '_AppStore.isLoggedIn',
    context: context,
  );

  @override
  bool get isLoggedIn {
    _$isLoggedInAtom.reportRead();
    return super.isLoggedIn;
  }

  @override
  set isLoggedIn(bool value) {
    _$isLoggedInAtom.reportWrite(value, super.isLoggedIn, () {
      super.isLoggedIn = value;
    });
  }

  late final _$isLoadingAtom = Atom(
    name: '_AppStore.isLoading',
    context: context,
  );

  @override
  bool get isLoading {
    _$isLoadingAtom.reportRead();
    return super.isLoading;
  }

  @override
  set isLoading(bool value) {
    _$isLoadingAtom.reportWrite(value, super.isLoading, () {
      super.isLoading = value;
    });
  }

  late final _$isShowAtom = Atom(name: '_AppStore.isShow', context: context);

  @override
  bool get isShow {
    _$isShowAtom.reportRead();
    return super.isShow;
  }

  @override
  set isShow(bool value) {
    _$isShowAtom.reportWrite(value, super.isShow, () {
      super.isShow = value;
    });
  }

  late final _$userNameAtom = Atom(
    name: '_AppStore.userName',
    context: context,
  );

  @override
  String? get userName {
    _$userNameAtom.reportRead();
    return super.userName;
  }

  @override
  set userName(String? value) {
    _$userNameAtom.reportWrite(value, super.userName, () {
      super.userName = value;
    });
  }

  late final _$userTokenAtom = Atom(
    name: '_AppStore.userToken',
    context: context,
  );

  @override
  String? get userToken {
    _$userTokenAtom.reportRead();
    return super.userToken;
  }

  @override
  set userToken(String? value) {
    _$userTokenAtom.reportWrite(value, super.userToken, () {
      super.userToken = value;
    });
  }

  late final _$deviceCategoryAtom = Atom(
    name: '_AppStore.deviceCategory',
    context: context,
  );

  @override
  String? get deviceCategory {
    _$deviceCategoryAtom.reportRead();
    return super.deviceCategory;
  }

  @override
  set deviceCategory(String? value) {
    _$deviceCategoryAtom.reportWrite(value, super.deviceCategory, () {
      super.deviceCategory = value;
    });
  }

  late final _$setIsLoginAsyncAction = AsyncAction(
    '_AppStore.setIsLogin',
    context: context,
  );

  @override
  Future<void> setIsLogin(bool value) {
    return _$setIsLoginAsyncAction.run(() => super.setIsLogin(value));
  }

  late final _$_AppStoreActionController = ActionController(
    name: '_AppStore',
    context: context,
  );

  @override
  void setDeviceCategory({required String getDeviceCategory}) {
    final _$actionInfo = _$_AppStoreActionController.startAction(
      name: '_AppStore.setDeviceCategory',
    );
    try {
      return super.setDeviceCategory(getDeviceCategory: getDeviceCategory);
    } finally {
      _$_AppStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  void setToken(String? token) {
    final _$actionInfo = _$_AppStoreActionController.startAction(
      name: '_AppStore.setToken',
    );
    try {
      return super.setToken(token);
    } finally {
      _$_AppStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  void setLoader(bool value) {
    final _$actionInfo = _$_AppStoreActionController.startAction(
      name: '_AppStore.setLoader',
    );
    try {
      return super.setLoader(value);
    } finally {
      _$_AppStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
isLoggedIn: ${isLoggedIn},
isLoading: ${isLoading},
isShow: ${isShow},
userName: ${userName},
userToken: ${userToken},
deviceCategory: ${deviceCategory}
    ''';
  }
}
