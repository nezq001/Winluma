using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Markup;

namespace Wsm
{
    internal static class BrandDesign
    {
        internal const string Product="Winluma",ShortName="Winluma",Slogan="Make Windows yours.";
        internal const string DarkBackground="#11141B",LightBackground="#F5F7FB";
        internal const string DarkRail="#0E1117",LightRail="#EDF1F8";
        internal const string DarkCard="#1B202B",LightCard="#FFFFFF";
        internal const string DarkLine="#303848",LightLine="#D9E0EC";
        internal const string DarkText="#EEF0F5",LightText="#202631";
        internal const string DarkMuted="#B0BBCE",LightMuted="#506078";
        internal const string DarkAccent="#A6BFFF",LightAccent="#294AB4";
        internal const string DarkTint="#253452",LightTint="#DFE8FF";
        internal const int RailWidth=220,RailCompactWidth=68,Radius=12,PagePadding=28;
        internal static bool Motion { get {return SystemParameters.ClientAreaAnimation&&!SystemParameters.HighContrast;} }

        internal static Style ButtonStyle()
        {
            string triggers=Motion?@"<Trigger.EnterActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName='hover' Storyboard.TargetProperty='Opacity' To='0.10' Duration='0:0:0.12'/></Storyboard></BeginStoryboard></Trigger.EnterActions><Trigger.ExitActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName='hover' Storyboard.TargetProperty='Opacity' To='0' Duration='0:0:0.12'/></Storyboard></BeginStoryboard></Trigger.ExitActions>":"<Setter TargetName='hover' Property='Opacity' Value='0.10'/>";
            return (Style)XamlReader.Parse(@"<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' TargetType='Button'><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Button'><Grid><Border x:Name='frame' CornerRadius='8' BorderThickness='1' BorderBrush='{TemplateBinding BorderBrush}' Background='{TemplateBinding Background}' Padding='{TemplateBinding Padding}'><ContentPresenter VerticalAlignment='Center' HorizontalAlignment='{TemplateBinding HorizontalContentAlignment}'/></Border><Border x:Name='hover' CornerRadius='8' Background='{TemplateBinding Foreground}' Opacity='0' IsHitTestVisible='False'/></Grid><ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'>"+triggers+@"</Trigger><Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='frame' Property='BorderBrush' Value='{Binding Foreground, RelativeSource={RelativeSource TemplatedParent}}'/><Setter TargetName='frame' Property='BorderThickness' Value='2'/></Trigger><Trigger Property='IsPressed' Value='True'><Setter TargetName='frame' Property='Opacity' Value='0.70'/></Trigger><Trigger Property='IsEnabled' Value='False'><Setter TargetName='frame' Property='Opacity' Value='0.64'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>");
        }

        internal static Style CheckStyle(bool light)
        {
            return (Style)XamlReader.Parse(@"<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' TargetType='CheckBox'>
  <Setter Property='Foreground' Value='"+(light?LightText:DarkText)+@"'/>
  <Setter Property='Template'><Setter.Value>
    <ControlTemplate TargetType='CheckBox'>
      <DockPanel Background='Transparent' MinHeight='26'>
        <Border x:Name='box' CornerRadius='4' BorderThickness='1' Width='17' Height='17' VerticalAlignment='Center'
                BorderBrush='"+(light?LightMuted:DarkMuted)+@"' Margin='0,0,6,0'>
          <Path x:Name='tick' Data='M 0,4 L 4,8 L 11,0' Stroke='"+(light?"#FFFFFF":"#10182D")+@"' StrokeThickness='2'
                HorizontalAlignment='Center' VerticalAlignment='Center' Visibility='Collapsed'/>
        </Border>
        <ContentPresenter Margin='{TemplateBinding Padding}' VerticalAlignment='Center' RecognizesAccessKey='True'/>
      </DockPanel>
      <ControlTemplate.Triggers>
        <Trigger Property='IsChecked' Value='True'>
          <Setter TargetName='box' Property='Background' Value='"+(light?LightAccent:DarkAccent)+@"'/>
          <Setter TargetName='box' Property='BorderBrush' Value='"+(light?LightAccent:DarkAccent)+@"'/>
          <Setter TargetName='tick' Property='Visibility' Value='Visible'/>
        </Trigger>
        <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='box' Property='BorderThickness' Value='2'/></Trigger>
        <Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='box' Property='BorderThickness' Value='2'/><Setter TargetName='box' Property='BorderBrush' Value='{Binding Foreground,RelativeSource={RelativeSource TemplatedParent}}'/></Trigger>
        <Trigger Property='IsEnabled' Value='False'><Setter Property='Opacity' Value='0.65'/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>");
        }

        internal static Style DetailsStyle()
        {
            return (Style)XamlReader.Parse(@"<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' TargetType='Expander'>
  <Setter Property='Template'><Setter.Value>
    <ControlTemplate TargetType='Expander'>
      <StackPanel>
        <ToggleButton x:Name='HeaderSite' Foreground='{TemplateBinding Foreground}' Content='{TemplateBinding Header}' Cursor='Hand'
                      IsChecked='{Binding IsExpanded, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}'>
          <ToggleButton.Template>
            <ControlTemplate TargetType='ToggleButton'>
              <Border x:Name='focus' BorderThickness='1' CornerRadius='4' Background='Transparent' MinHeight='28'>
                <DockPanel>
                  <Path x:Name='arrow' Data='M 1,0 L 6,5 L 1,10' Stroke='{TemplateBinding Foreground}' StrokeThickness='1.6'
                        Width='12' Height='12' Margin='5,0,8,0' VerticalAlignment='Center'/>
                  <ContentPresenter VerticalAlignment='Center' RecognizesAccessKey='True'/>
                </DockPanel>
              </Border>
              <ControlTemplate.Triggers>
                <Trigger Property='IsChecked' Value='True'><Setter TargetName='arrow' Property='Data' Value='M 0,3 L 5,8 L 10,3'/></Trigger>
                <Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='focus' Property='BorderBrush' Value='{Binding Foreground,RelativeSource={RelativeSource TemplatedParent}}'/></Trigger>
                <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='arrow' Property='StrokeThickness' Value='2.5'/></Trigger>
              </ControlTemplate.Triggers>
            </ControlTemplate>
          </ToggleButton.Template>
        </ToggleButton>
        <ContentPresenter x:Name='ExpandSite' Visibility='Collapsed' Margin='0,4,0,0'/>
      </StackPanel>
      <ControlTemplate.Triggers>
        <Trigger Property='IsExpanded' Value='True'><Setter TargetName='ExpandSite' Property='Visibility' Value='Visible'/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>");
        }

        internal static Style ScrollStyle(bool light)
        {
            string rail=light?LightBackground:DarkBackground,thumb=light?"#A4B0C0":"#535C6C",active=light?"#71829A":"#8290A4";
            return (Style)XamlReader.Parse(@"<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' TargetType='ScrollBar'><Setter Property='Width' Value='10'/><Setter Property='Background' Value='"+rail+@"'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ScrollBar'><Border Background='{TemplateBinding Background}' Padding='1'><Track x:Name='PART_Track' Orientation='{TemplateBinding Orientation}' IsDirectionReversed='True'><Track.DecreaseRepeatButton><RepeatButton x:Name='previous' Command='{x:Static ScrollBar.PageUpCommand}' Opacity='0'/></Track.DecreaseRepeatButton><Track.Thumb><Thumb MinHeight='22' Background='"+thumb+@"'><Thumb.Template><ControlTemplate TargetType='Thumb'><Border x:Name='handle' Background='{TemplateBinding Background}' CornerRadius='4'/><ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='handle' Property='Background' Value='"+active+@"'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb><Track.IncreaseRepeatButton><RepeatButton x:Name='next' Command='{x:Static ScrollBar.PageDownCommand}' Opacity='0'/></Track.IncreaseRepeatButton></Track></Border><ControlTemplate.Triggers><Trigger Property='Orientation' Value='Horizontal'><Setter TargetName='PART_Track' Property='IsDirectionReversed' Value='False'/><Setter TargetName='previous' Property='Command' Value='{x:Static ScrollBar.PageLeftCommand}'/><Setter TargetName='next' Property='Command' Value='{x:Static ScrollBar.PageRightCommand}'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter><Style.Triggers><Trigger Property='Orientation' Value='Horizontal'><Setter Property='Width' Value='Auto'/><Setter Property='Height' Value='10'/></Trigger></Style.Triggers></Style>");
        }

        internal static FrameworkElement Mark(Brush ink,double size)
        {
            var grid=new Grid{Width=64,Height=64};
            grid.Children.Add(new Path{Data=Geometry.Parse("M 11,22 L 20,45 Q 22,50 24.5,45 L 32,29 L 39.5,45 Q 42,50 44,45 L 53,16"),Stroke=ink,StrokeThickness=7,StrokeLineJoin=PenLineJoin.Round,StrokeStartLineCap=PenLineCap.Round,StrokeEndLineCap=PenLineCap.Round,Stretch=Stretch.None});
            grid.Children.Add(new Path{Data=Geometry.Parse("M 32,6 Q 33,14 41,15 Q 33,16 32,24 Q 31,16 23,15 Q 31,14 32,6 Z"),Fill=ink,Stretch=Stretch.None});
            return new Viewbox{Width=size,Height=size,Child=grid};
        }

        internal static void Enter(UIElement element)
        {
            element.BeginAnimation(UIElement.OpacityProperty,null);
            if(!Motion)return;
            element.BeginAnimation(UIElement.OpacityProperty,new DoubleAnimation(0.78,1,TimeSpan.FromMilliseconds(200)){EasingFunction=new QuadraticEase{EasingMode=EasingMode.EaseOut},FillBehavior=FillBehavior.Stop});
        }

        internal static FrameworkElement Scanner(Brush accent,Brush line,Brush tint)
        {
            var grid=new Grid{Width=104,Height=104,HorizontalAlignment=HorizontalAlignment.Center,Margin=new Thickness(0,0,0,14)};
            grid.Children.Add(new Ellipse{Margin=new Thickness(6),Stroke=line,StrokeThickness=2});
            grid.Children.Add(new Border{Width=62,Height=62,Background=tint,CornerRadius=new CornerRadius(24),Child=Mark(accent,30)});
            var arc=new Path{Data=Geometry.Parse("M 52,6 A 46,46 0 0 1 98,52"),Stroke=accent,StrokeThickness=3,StrokeStartLineCap=PenLineCap.Round,StrokeEndLineCap=PenLineCap.Round,Width=104,Height=104,Stretch=Stretch.None};
            var rotation=new RotateTransform(0,52,52);arc.RenderTransform=rotation;grid.Children.Add(arc);
            Window owner=null;
            Action update=()=>{
                rotation.BeginAnimation(RotateTransform.AngleProperty,null);
                if(Motion&&grid.IsVisible&&owner!=null&&owner.IsActive)
                    rotation.BeginAnimation(RotateTransform.AngleProperty,new DoubleAnimation(0,360,TimeSpan.FromMilliseconds(1500)){RepeatBehavior=RepeatBehavior.Forever});
            };
            EventHandler active=(s,e)=>update();
            grid.Loaded+=delegate{owner=Window.GetWindow(grid);if(owner!=null){owner.Activated+=active;owner.Deactivated+=active;}update();};
            grid.IsVisibleChanged+=delegate{update();};
            grid.Unloaded+=delegate{if(owner!=null){owner.Activated-=active;owner.Deactivated-=active;owner=null;}rotation.BeginAnimation(RotateTransform.AngleProperty,null);};
            return grid;
        }
    }
}
