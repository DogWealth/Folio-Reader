using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

// Windows ships SQLite. All statements are fixed here and inputs are bound separately.
// One note is one versioned document, including its anchors and dialogue snapshot.
sealed class KnowledgeStore : IDisposable {
    const string Lib="winsqlite3.dll";
    [DllImport(Lib,CharSet=CharSet.Unicode,ExactSpelling=true)] static extern int sqlite3_open16(string filename,out IntPtr db);
    [DllImport(Lib)] static extern int sqlite3_close(IntPtr db);
    [DllImport(Lib)] static extern int sqlite3_busy_timeout(IntPtr db,int milliseconds);
    [DllImport(Lib,CharSet=CharSet.Unicode,ExactSpelling=true)] static extern int sqlite3_prepare16_v2(IntPtr db,string sql,int bytes,out IntPtr stmt,IntPtr tail);
    [DllImport(Lib,CharSet=CharSet.Unicode,ExactSpelling=true)] static extern int sqlite3_bind_text16(IntPtr stmt,int pos,string text,int bytes,IntPtr destroy);
    [DllImport(Lib)] static extern int sqlite3_step(IntPtr stmt);
    [DllImport(Lib)] static extern IntPtr sqlite3_column_text16(IntPtr stmt,int col);
    [DllImport(Lib)] static extern int sqlite3_finalize(IntPtr stmt);
    [DllImport(Lib)] static extern int sqlite3_changes(IntPtr db);
    [DllImport(Lib)] static extern IntPtr sqlite3_errmsg16(IntPtr db);
    IntPtr handle;
    public KnowledgeStore(string path){
        try{
            Check(sqlite3_open16(path,out handle));
            Check(sqlite3_busy_timeout(handle,3000));
            Run("CREATE TABLE IF NOT EXISTS notes (id TEXT PRIMARY KEY, revision INTEGER NOT NULL, updated INTEGER NOT NULL, payload TEXT NOT NULL)");
        }catch{Dispose();throw;}
    }
    void Check(int status) {
        if(status!=0)throw new Exception("知识库读写失败。"+(handle==IntPtr.Zero?"":Marshal.PtrToStringUni(sqlite3_errmsg16(handle))));
    }
    List<string> Run(string sql,params string[] args) {
        var rows=new List<string>();
        IntPtr stmt;
        Check(sqlite3_prepare16_v2(handle,sql,-1,out stmt,IntPtr.Zero));
        try {
            for(int i=0;i<args.Length;i++)Check(sqlite3_bind_text16(stmt,i+1,args[i],-1,new IntPtr(-1)));
            int result;
            while((result=sqlite3_step(stmt))==100)rows.Add(Marshal.PtrToStringUni(sqlite3_column_text16(stmt,0)));
            if(result!=101)Check(result);
        }finally{sqlite3_finalize(stmt);}
        return rows;
    }
    public List<string> Page(int offset){
        return Run("SELECT payload FROM notes ORDER BY updated DESC,id LIMIT 10 OFFSET ?",offset.ToString());
    }
    public void Save(string id,int revision,string updated,string payload){
        if(payload.Length>300000)throw new Exception("笔记太长，请分成几条保存。");
        if(revision==1)Run("INSERT OR IGNORE INTO notes(id,revision,updated,payload) VALUES(?,1,?,?)",id,updated,payload);
        else Run("UPDATE notes SET revision=revision+1,updated=?,payload=? WHERE id=? AND revision=?",updated,payload,id,(revision-1).ToString());
        if(sqlite3_changes(handle)!=1)throw new Exception("这条笔记在其他窗口有更新。请先复制修改内容，然后重新打开知识库。");
    }
    public void Dispose(){if(handle!=IntPtr.Zero){sqlite3_close(handle);handle=IntPtr.Zero;}}
}
