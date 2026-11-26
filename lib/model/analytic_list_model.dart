class AnalyticsListModel {
  bool? status;
  List<Data>? data;
  String? message;

  AnalyticsListModel({this.status, this.data, this.message});

  AnalyticsListModel.fromJson(Map<String, dynamic> json) {
    status = json['status'];
    if (json['data'] != null) {
      data = <Data>[];
      json['data'].forEach((v) {
        data!.add(Data.fromJson(v));
      });
    }
    message = json['message'];
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['status'] = status;
    if (this.data != null) {
      data['data'] = this.data!.map((v) => v.toJson()).toList();
    }
    data['message'] = message;
    return data;
  }
}

class Data {
  Genre? genre;
  int? count;

  Data({this.genre, this.count});

  Data.fromJson(Map<String, dynamic> json) {
    final rawGenre = json['genre'];
    if (rawGenre is Map) {
      genre = Genre.fromJson(Map<String, dynamic>.from(rawGenre));
    } else if (rawGenre is String && rawGenre.trim().isNotEmpty) {
      genre = Genre(name: rawGenre.trim());
    }
    final rawCount = json['count'];
    if (rawCount is int) {
      count = rawCount;
    } else if (rawCount is num) {
      count = rawCount.toInt();
    } else if (rawCount != null) {
      count = int.tryParse(rawCount.toString());
    }
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    if (genre != null) {
      data['genre'] = genre!.toJson();
    }
    data['count'] = count;
    return data;
  }
}

class Genre {
  int? id;
  int? categoryId;
  String? name;
  String? type;
  String? createdAt;
  String? updatedAt;

  Genre(
      {this.id,
      this.categoryId,
      this.name,
      this.type,
      this.createdAt,
      this.updatedAt});

  Genre.fromJson(Map<String, dynamic> json) {
    id = json['id'];
    categoryId = json['category_id'];
    name = json['name'];
    type = json['type'];
    createdAt = json['created_at'];
    updatedAt = json['updated_at'];
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['id'] = id;
    data['category_id'] = categoryId;
    data['name'] = name;
    data['type'] = type;
    data['created_at'] = createdAt;
    data['updated_at'] = updatedAt;
    return data;
  }
}
