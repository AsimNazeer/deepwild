import com.android.apksig.*;
import java.io.*;import java.security.*;import java.security.cert.X509Certificate;import java.util.*;
public class Sign {
  public static void main(String[] a) throws Exception {
    if (a[0].equals("verify")) {
      ApkVerifier.Result r = new ApkVerifier.Builder(new File(a[1])).build().verify();
      System.out.println("verified=" + r.isVerified() + " v1=" + r.isVerifiedUsingV1Scheme() + " v2=" + r.isVerifiedUsingV2Scheme());
      for (Object e : r.getErrors()) System.out.println("ERR " + e);
      System.exit(r.isVerified() ? 0 : 1);
    }
    // sign <ks> <alias> <pass> <in> <out>
    KeyStore ks = KeyStore.getInstance("PKCS12");
    try (FileInputStream f = new FileInputStream(a[0])) { ks.load(f, a[2].toCharArray()); }
    PrivateKey k = (PrivateKey) ks.getKey(a[1], a[2].toCharArray());
    X509Certificate c = (X509Certificate) ks.getCertificate(a[1]);
    ApkSigner.SignerConfig sc = new ApkSigner.SignerConfig.Builder("CERT", k, List.of(c)).build();
    new ApkSigner.Builder(List.of(sc)).setInputApk(new File(a[3])).setOutputApk(new File(a[4]))
      .setV1SigningEnabled(false).setV2SigningEnabled(true).build().sign();
    System.out.println("signed " + a[4]);
  }
}
