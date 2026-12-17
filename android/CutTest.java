import app.vinyltone.lab.Cut;
import java.util.*;
class CutTest {
    public static void main(String[] args) {
        var a=new Cut(List.of(190.,201.),List.of(),"Demo");
        assert a.getSize()==7 && a.getRpm()==1 && a.getSides().size()==2;
        var b=new Cut(Collections.nCopies(4,235.),List.of(),"Demo");
        assert b.getSize()==10 && b.getRpm()==1;
        var c=new Cut(Collections.nCopies(16,300.),List.of(),"Demo");
        assert c.getSize()==12 && c.getRpm()==0 && c.getSides().size()==4;
        assert c.duration(1)==2400.;
        var d=new Cut(List.of(120.,180.,220.),List.of(1,2,2),"Demo");
        assert d.getSides().get(1).isEmpty() && d.duration(1)==400.;
        Random r=new Random(42);
        for(int count=1;count<120;count++){
            var times=new ArrayList<Double>();
            for(int i=0;i<count;i++)times.add(30.+r.nextInt(1600));
            var cut=new Cut(times,List.of(),"Demo");
            int next=0;
            for(var side:cut.getSides()){
                double length=0;
                for(int i:side){assert i==next++;length+=times.get(i);}
                assert side.size()==1 || length<=cut.getLimit();
            }
            assert next==count;
        }
        System.out.println("Cut tests passed");
    }
}
