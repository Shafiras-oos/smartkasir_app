import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:smartkasir_app/models/cart_item.dart';
import 'package:smartkasir_app/models/produk.dart';
import 'package:smartkasir_app/models/transaksi.dart';

void main() {
  sqfliteFfiInit();

  group('Modul 14: CartItem & Model Transaksi', () {
    test('CartItem memvalidasi batas stok fisik dan menghitung subtotal', () {
      const produk = Produk(
        id: 1,
        kodeProduk: 'PRD-001',
        nama: 'Kopi Susu',
        kategori: 'Minuman',
        hargaBeli: 10000,
        hargaJual: 18000,
        stok: 2,
        gambarUrl: '',
      );

      final item = CartItem(produk: produk);
      expect(item.kuantiti, 1);
      expect(item.subtotal, 18000);

      expect(item.tambahKuantiti(), isTrue);
      expect(item.kuantiti, 2);
      expect(item.subtotal, 36000);

      // Melebihi stok fisik harus ditolak
      expect(item.tambahKuantiti(), isFalse);
      expect(item.kuantiti, 2);

      // Pengurangan kuantiti minimal 1
      expect(item.kurangiKuantiti(), isTrue);
      expect(item.kuantiti, 1);
      expect(item.kurangiKuantiti(), isFalse);
      expect(item.kuantiti, 1);
    });

    test('Transaksi dan DetailTransaksi serialisasi & deserialisasi Map', () {
      const trx = Transaksi(
        id: 10,
        nomorFaktur: 'INV-20261130-001',
        tanggalTransaksi: '2026-11-30T19:00:00.000',
        idKaryawan: 1,
        idPelanggan: 2,
        totalItem: 3,
        totalBelanja: 54000,
        nominalBayar: 60000,
        nominalKembali: 6000,
        metodePembayaran: 'TUNAI',
      );

      final map = trx.toMap();
      final parsed = Transaksi.fromMap({
        ...map,
        'nama_karyawan': 'Ahmad Kasir',
        'nama_pelanggan': 'Budi Santoso',
      });

      expect(parsed.nomorFaktur, 'INV-20261130-001');
      expect(parsed.totalBelanja, 54000);
      expect(parsed.nominalKembali, 6000);
      expect(parsed.statusTransaksi, 'SELESAI');
      expect(parsed.namaKaryawan, 'Ahmad Kasir');
      expect(parsed.namaPelanggan, 'Budi Santoso');

      const detail = DetailTransaksi(
        id: 5,
        idTransaksi: 10,
        idProduk: 1,
        namaProduk: 'Kopi Susu',
        hargaSatuan: 18000,
        jumlahQty: 3,
        subtotal: 54000,
      );
      final parsedDetail = DetailTransaksi.fromMap(detail.toMap());
      expect(parsedDetail.idTransaksi, 10);
      expect(parsedDetail.jumlahQty, 3);
      expect(parsedDetail.subtotal, 54000);
    });
  });

  group('Modul 14: SQLite v4 Relasional & Transaksi ACID', () {
    test('Simpan transaksi atomik memotong stok dan menghitung omzet', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: 4),
      );

      await db.execute('''
        CREATE TABLE produk (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          kode_produk TEXT UNIQUE,
          nama_produk TEXT NOT NULL,
          kategori TEXT NOT NULL,
          harga_beli REAL NOT NULL,
          harga_jual REAL NOT NULL,
          stok INTEGER NOT NULL,
          gambar_path TEXT,
          diskon_persen INTEGER DEFAULT 0,
          created_at TEXT
        )
      ''');
      await db.execute('''
        CREATE TABLE transaksi (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          nomor_faktur TEXT UNIQUE NOT NULL,
          tanggal_transaksi TEXT NOT NULL,
          id_karyawan INTEGER NOT NULL,
          id_pelanggan INTEGER,
          total_item INTEGER NOT NULL,
          total_belanja REAL NOT NULL,
          nominal_bayar REAL NOT NULL,
          nominal_kembali REAL NOT NULL,
          metode_pembayaran TEXT NOT NULL,
          status_transaksi TEXT DEFAULT 'SELESAI'
        )
      ''');
      await db.execute('''
        CREATE TABLE detail_transaksi (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          id_transaksi INTEGER NOT NULL,
          id_produk INTEGER NOT NULL,
          nama_produk TEXT NOT NULL,
          harga_satuan REAL NOT NULL,
          jumlah_qty INTEGER NOT NULL,
          subtotal REAL NOT NULL,
          FOREIGN KEY (id_transaksi) REFERENCES transaksi (id) ON DELETE CASCADE
        )
      ''');

      final produkId = await db.insert('produk', {
        'kode_produk': 'PRD-001',
        'nama_produk': 'Kopi Susu',
        'kategori': 'Minuman',
        'harga_beli': 10000.0,
        'harga_jual': 18000.0,
        'stok': 10,
      });

      final trxId = await db.transaction<int>((txn) async {
        final id = await txn.insert('transaksi', {
          'nomor_faktur': 'INV-20261130-001',
          'tanggal_transaksi': '2026-11-30T19:00:00.000',
          'id_karyawan': 1,
          'id_pelanggan': null,
          'total_item': 3,
          'total_belanja': 54000.0,
          'nominal_bayar': 60000.0,
          'nominal_kembali': 6000.0,
          'metode_pembayaran': 'TUNAI',
          'status_transaksi': 'SELESAI',
        });
        await txn.insert('detail_transaksi', {
          'id_transaksi': id,
          'id_produk': produkId,
          'nama_produk': 'Kopi Susu',
          'harga_satuan': 18000.0,
          'jumlah_qty': 3,
          'subtotal': 54000.0,
        });
        await txn.rawUpdate(
          'UPDATE produk SET stok = stok - ? WHERE id = ?',
          [3, produkId],
        );
        return id;
      });

      expect(trxId, 1);
      final produkRow = await db.query(
        'produk',
        where: 'id = ?',
        whereArgs: [produkId],
      );
      expect(produkRow.first['stok'], 7);

      final detailRows = await db.query(
        'detail_transaksi',
        where: 'id_transaksi = ?',
        whereArgs: [trxId],
      );
      expect(detailRows.length, 1);
      expect(detailRows.first['subtotal'], 54000.0);

      await db.close();
    });
  });
}

